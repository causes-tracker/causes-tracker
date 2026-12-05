# NativeLink

The local remote-execution executor for buck2.
NativeLink runs one process combining CAS, action cache, scheduler, and a sandboxed worker, and serves the remote-execution API on `127.0.0.1:50051`.
buck2's launcher (`tools/buck2/buck2.sh`) starts it on demand.

This directory holds the pinned installer, the two server configs, and the buck2 targets that build the worker-image pieces (busybox and a minimal rootfs) used inside the sandbox.

The worker sandbox is achieved via crun + a custom busybox root image with NativeLink bind mounted in.
The bind mount permits NativeLink to be updated without changing the rootfs, which reduces cache churn - the worker container image digest is a CAS input.

`config.json5` is used to configure NativeLink.
When BuildBuddy is in use, `config-bb.json5.template` is used to generate `.nativelink.json5` (gitignored) with the BuildBuddy API key.

## Changing the rootfs digest

`pin.bzl`'s `WORKER_LAYER_DIGEST` is the single source of truth for the worker image.
It feeds two independent things: `tools/nativelink/BUCK`'s `worker_layer` validates that `:layer_build`'s output hashes to this value, and `platforms/BUCK`'s `image_build` platform advertises it as the `container-image` remote-execution property on every `image_build`-platform action (see `platforms/defs.bzl`).

The scheduler's `container-image` property type is `exact` (`config.json5`, `config-bb.json5.template`), not `priority`: a mismatched request simply can't schedule, rather than running anyway and filing its result under the wrong image's label.
That's deliberate — it's what makes a cached action result trustworthy as "produced by this image."
A looser type like `priority` would still bust the cache on a digest bump (the property is baked into the action's hash client-side, independent of the scheduler's matching mode), but wouldn't stop a mismatched worker from actually executing the request.

The consequence: the worker construction actions (`:busybox`, `:rootfs`, `:layer_build`) are themselves `image_build`-platform actions, so they too request `container-image = <current pin>` and can only run on a worker already advertising that exact digest.
That's fine for steady state (build normally, worker and pin already agree).

But when the pin in source changes under a running session, builds fail.
The running NativeLink still advertises the old digest, so the scheduler refuses every remotely-executed action that misses the cache: `Action cannot be scheduled, no worker can satisfy: 'container-image'`.
What to do depends on where the new pin came from.
If it arrived by rebasing onto or checking out a merged bump, run `buck2 kill`: the next command starts NativeLink on the new pin.
If you are making the bump, keep the session and carry on from step 3 below.
Restarting instead would get you a build, but it skips the check that matters: the launcher builds the new image on your machine, so nothing shows that the old image can build its successor.

To actually validate a digest bump before committing to it, run the new rootfs's construction *on the still-live old worker*, with the platform's advertised digest deliberately pointed at the old value while the content being built and checked comes from the new pin already in source.
`platforms/defs.bzl`'s `container_image` supports this via a `-c` override that takes priority over the `pin.bzl`-derived default:

```sh
# 1. On master (old pin), start a normal session — NativeLink comes up
#    advertising the old digest.
buck2 build //...

# 2. Switch the working copy to the PR (new rootfs), without touching the
#    running buck2 daemon or NativeLink.
jj edit <pr-branch>

# 3. If the PR changes the rootfs without re-pinning it, write the new
#    manifest and digest.
#    The launcher refuses to start over a stale pin, which is why this
#    needs the session step 1 started.
#    The pin goes last: once written, layer builds request a worker
#    advertising the new digest, and none is running yet.
#    pin_update prints the digest it replaces, which step 4 needs.
buck2 run //tools/nativelink:rootfs_manifest_update
buck2 run //tools/nativelink:pin_update

# 4. Force the construction/validation actions onto the still-running old
#    worker by pinning the platform property to the OLD digest, while the
#    actions themselves build and check against whatever pin.bzl says now
#    (the new digest). A pass here proves the new rootfs is buildable and
#    hermetic using only the old image's tools.
buck2 build -c image_build.container_image=<old-digest> \
  '//tools/nativelink:layer[layer][digest]'

# 5. Only now is it safe to retire the old worker.
buck2 kill

# 6. Fresh boot picks up the new pin for both the worker's advertised
#    digest and every action's requested digest; run the full suite to
#    catch regressions under the new image.
buck2 build //...
```

If step 4 fails, the new rootfs isn't safely buildable from the current image — fix that before merging the pin bump, not after.
