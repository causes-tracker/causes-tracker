# A C toolchain on clang, targeting musl; Rust binaries link through it and run
# on the from-scratch worker.
# The archiver, objcopy and strip are the llvm tools from the Rust sysroot, and
# clang links through that sysroot's lld.
# The prelude's placeholder variables need objcopy, and its rust and cxx rules
# declare a strip action for every library.

load(
    "@prelude//cxx:cxx_toolchain_types.bzl",
    "BinaryUtilitiesInfo",
    "CCompilerInfo",
    "CxxCompilerInfo",
    "CxxInternalTools",
    "LinkerInfo",
    "LinkerType",
    "ShlibInterfacesMode",
    "cxx_toolchain_infos",
)
load("@prelude//cxx:headers.bzl", "HeaderMode")
load("@prelude//cxx:linker.bzl", "is_pdb_generated")
load("@prelude//linking:link_info.bzl", "LinkStyle")

def _clang_cxx_toolchain_impl(ctx: AnalysisContext) -> list[Provider]:
    clang = ctx.attrs.clang_tools[DefaultInfo].default_outputs
    llvm = ctx.attrs.llvm_tools[DefaultInfo].default_outputs

    def tool(tree: list[Artifact], name: str) -> cmd_args:
        return cmd_args(cmd_args(tree, format = "{}/bin/" + name), hidden = tree)

    sysroot = ctx.attrs.sysroot[DefaultInfo].default_outputs[0]
    target = [
        "--target=" + ctx.attrs.target,
        cmd_args(sysroot, format = "--sysroot={}"),
        cmd_args(sysroot, format = "-resource-dir={}/" + ctx.attrs.resource_dir),
        # A compile of more than one job, as of an assembly file, runs each as
        # a child clang. clang would start the file it was loaded from, which
        # is the musl loader; this makes it start argv[0], the shim.
        "-no-canonical-prefixes",
    ]
    linker_type = LinkerType("gnu")
    return [DefaultInfo()] + cxx_toolchain_infos(
        internal_tools = ctx.attrs._cxx_internal_tools[CxxInternalTools],
        platform_name = ctx.attrs.target.split("-")[0],
        c_compiler_info = CCompilerInfo(
            compiler = RunInfo(args = tool(clang, "clang")),
            compiler_type = "clang",
            compiler_flags = cmd_args(target),
            preprocessor_flags = cmd_args(),
        ),
        cxx_compiler_info = CxxCompilerInfo(
            compiler = RunInfo(args = tool(clang, "clang")),
            compiler_type = "clang",
            compiler_flags = cmd_args(target),
            preprocessor_flags = cmd_args(),
        ),
        linker_info = LinkerInfo(
            archiver = RunInfo(args = tool(llvm, "llvm-ar")),
            archiver_type = "gnu",
            archiver_supports_argfiles = True,
            archive_objects_locally = False,
            binary_extension = "",
            link_binaries_locally = False,
            link_style = LinkStyle("static"),
            linker = RunInfo(args = tool(clang, "clang")),
            linker_flags = cmd_args(
                target,
                cmd_args(tool(llvm, "ld.lld"), format = "--ld-path={}"),
                cmd_args(ctx.attrs.link_libs[DefaultInfo].default_outputs[0], format = "-L{}"),
            ),
            object_file_extension = "o",
            shlib_interfaces = ShlibInterfacesMode("disabled"),
            shared_dep_runtime_ld_flags = [],
            shared_library_name_default_prefix = "lib",
            shared_library_name_format = "{}.so",
            shared_library_versioned_name_format = "{}.so.{}",
            static_dep_runtime_ld_flags = [],
            static_library_extension = "a",
            static_pic_dep_runtime_ld_flags = [],
            independent_shlib_interface_linker_flags = [],
            type = linker_type,
            use_archiver_flags = True,
            is_pdb_generated = is_pdb_generated(linker_type, []),
        ),
        binary_utilities_info = BinaryUtilitiesInfo(
            objcopy = RunInfo(args = tool(llvm, "llvm-objcopy")),
            strip = RunInfo(args = tool(llvm, "llvm-strip")),
        ),
        header_mode = HeaderMode("symlink_tree_only"),
    )

clang_cxx_toolchain = rule(
    impl = _clang_cxx_toolchain_impl,
    attrs = {
        "clang_tools": attrs.exec_dep(providers = [DefaultInfo], doc = "Tree whose bin/ runs clang."),
        "link_libs": attrs.dep(providers = [DefaultInfo], doc = "Directory searched first for shared libraries: the libc and libgcc_s that proc macros load under rustc."),
        "llvm_tools": attrs.exec_dep(providers = [DefaultInfo], doc = "Tree whose bin/ runs ld.lld, llvm-ar, llvm-objcopy and llvm-strip."),
        "resource_dir": attrs.string(doc = "Sysroot-relative directory of clang's own headers."),
        "sysroot": attrs.dep(providers = [DefaultInfo], doc = "Tree holding the C library and kernel headers under usr/include, and resource_dir."),
        "target": attrs.string(doc = "clang target triple, e.g. x86_64-unknown-linux-musl."),
        "_cxx_internal_tools": attrs.default_only(attrs.dep(providers = [CxxInternalTools], default = "prelude//cxx/tools:internal_tools")),
    },
    is_toolchain_rule = True,
)
