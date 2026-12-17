const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // ── Modules ──────────────────────────────────────────────
    const rut_mod = b.createModule(.{
        .root_source_file = b.path("src/rut.zig"),
        .target = target,
        .optimize = optimize,
    });

    const c_api_mod = b.createModule(.{
        .root_source_file = b.path("src/c_api.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
        .strip = optimize != .debug,
        .imports = &.{
            .{ .name = "rut", .module = rut_mod },
        },
    });

    const main_mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "rut", .module = rut_mod },
        },
    });

    const test_mod = b.createModule(.{
        .root_source_file = b.path("src/test_rut.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "rut", .module = rut_mod },
        },
    });

    // ── Static library ───────────────────────────────────────
    const static_lib = b.addLibrary(.{
        .linkage = .static,
        .name = "rut",
        .root_module = rut_mod,
    });
    static_lib.installHeader(b.path("src/rut.zig"), "rut.zig");
    b.installArtifact(static_lib);

    // ── Shared library (C-ABI) ──────────────────────────────
    const shared_lib = b.addLibrary(.{
        .linkage = .dynamic,
        .name = "rut",
        .root_module = c_api_mod,
    });
    b.installArtifact(shared_lib);

    // ── Static library (C-ABI) ─────────────────────────────
    const c_static_lib = b.addLibrary(.{
        .linkage = .static,
        .name = "rut_c",
        .root_module = c_api_mod,
    });
    c_static_lib.installHeader(b.path("include/rut.h"), "rut.h");
    b.installArtifact(c_static_lib);

    // ── Executable ───────────────────────────────────────────
    const exe = b.addExecutable(.{
        .name = "rut",
        .root_module = main_mod,
    });
    b.installArtifact(exe);

    // ── Run step ─────────────────────────────────────────────
    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());
    run_cmd.addPassthruArgs();
    const run_step = b.step("run", "Run the rut CLI");
    run_step.dependOn(&run_cmd.step);

    // ── Tests ────────────────────────────────────────────────
    const tests = b.addTest(.{
        .root_module = test_mod,
    });
    const run_tests = b.addRunArtifact(tests);
    const test_step = b.step("test", "Run unit tests");
    test_step.dependOn(&run_tests.step);

    // ── Benchmark ──────────────────────────────────────────
    const bench_mod = b.createModule(.{
        .root_source_file = b.path("src/bench.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "rut", .module = rut_mod },
        },
    });

    const bench_exe = b.addExecutable(.{
        .name = "bench",
        .root_module = bench_mod,
    });
    b.installArtifact(bench_exe);

    const run_bench = b.addRunArtifact(bench_exe);
    run_bench.step.dependOn(b.getInstallStep());
    const bench_step = b.step("bench", "Run benchmark");
    bench_step.dependOn(&run_bench.step);

    // ── Benchmark (computation only) ───────────────────────
    const bench_comp_mod = b.createModule(.{
        .root_source_file = b.path("src/bench_comp.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "rut", .module = rut_mod },
        },
    });

    const bench_comp_exe = b.addExecutable(.{
        .name = "bench_comp",
        .root_module = bench_comp_mod,
    });
    b.installArtifact(bench_comp_exe);

    const run_bench_comp = b.addRunArtifact(bench_comp_exe);
    run_bench_comp.step.dependOn(b.getInstallStep());
    const bench_comp_step = b.step("bench-comp", "Run benchmark (computation only)");
    bench_comp_step.dependOn(&run_bench_comp.step);

    // ── pkg-config files ────────────────────────────────────
    const wf = b.addWriteFiles();
    const pc_prefix = b.option([]const u8, "pc-prefix", "Install prefix for pkg-config files") orelse "/usr/local";

    const shared_pc = b.fmt(
        \\prefix={s}
        \\libdir=${{prefix}}/lib
        \\includedir=${{prefix}}/include
        \\
        \\Name: librut
        \\Description: Biblioteca para validacion de RUT chileno
        \\Version: 0.3.0
        \\Libs: -L${{libdir}} -lrut
        \\Cflags: -I${{includedir}}
    , .{pc_prefix});

    const static_pc = b.fmt(
        \\prefix={s}
        \\libdir=${{prefix}}/lib
        \\includedir=${{prefix}}/include
        \\
        \\Name: librut-static
        \\Description: Biblioteca para validacion de RUT chileno (estatica)
        \\Version: 0.3.0
        \\Libs: -L${{libdir}} -lrut_c
        \\Cflags: -I${{includedir}}
    , .{pc_prefix});

    const shared_pc_file = wf.add("librut.pc", shared_pc);
    const static_pc_file = wf.add("librut-static.pc", static_pc);

    b.getInstallStep().dependOn(
        &b.addInstallFileWithDir(shared_pc_file, .{ .custom = "lib/pkgconfig" }, "librut.pc").step,
    );
    b.getInstallStep().dependOn(
        &b.addInstallFileWithDir(static_pc_file, .{ .custom = "lib/pkgconfig" }, "librut-static.pc").step,
    );

    // ── Multi-target C-ABI distribution (`zig build libs`) ───
    const libs_step = b.step("libs", "Cross-compile static and dynamic C-ABI libraries for all targets");
    const strip_dist = optimize != .debug;

    const static_targets = [_][]const u8{
        "x86_64-linux-musl",
        "aarch64-linux-musl",
        "riscv64-linux-musl",
        "aarch64-macos",
        "x86_64-macos",
        "x86_64-freebsd",
        "aarch64-freebsd",
        "x86_64-windows-gnu",
        "aarch64-windows-gnu",
    };

    const dynamic_targets = [_][]const u8{
        "x86_64-linux-gnu",
        "aarch64-linux-gnu",
        "riscv64-linux-gnu",
        "x86_64-windows-gnu",
        "aarch64-windows-gnu",
    };

    libs_step.dependOn(
        &b.addInstallFileWithDir(b.path("include/rut.h"), .{ .custom = "dist/include" }, "rut.h").step,
    );

    for (static_targets) |triple| {
        const query = std.Target.Query.parse(.{ .arch_os_abi = triple }) catch unreachable;
        const resolved = b.resolveTargetQuery(query);
        const t_rut_mod = b.createModule(.{
            .root_source_file = b.path("src/rut.zig"),
            .target = resolved,
            .optimize = optimize,
        });
        const t_c_mod = b.createModule(.{
            .root_source_file = b.path("src/c_api.zig"),
            .target = resolved,
            .optimize = optimize,
            .pic = true,
            .strip = strip_dist,
            .imports = &.{
                .{ .name = "rut", .module = t_rut_mod },
            },
        });
        const lib = b.addLibrary(.{
            .linkage = .static,
            .name = "rut_c",
            .root_module = t_c_mod,
        });
        const install = b.addInstallArtifact(lib, .{
            .dest_dir = .{ .override = .{ .custom = b.fmt("dist/lib/{s}", .{triple}) } },
            .h_dir = .disabled,
        });
        libs_step.dependOn(&install.step);
    }

    for (dynamic_targets) |triple| {
        const query = std.Target.Query.parse(.{ .arch_os_abi = triple }) catch unreachable;
        const resolved = b.resolveTargetQuery(query);
        const t_rut_mod = b.createModule(.{
            .root_source_file = b.path("src/rut.zig"),
            .target = resolved,
            .optimize = optimize,
        });
        const t_c_mod = b.createModule(.{
            .root_source_file = b.path("src/c_api.zig"),
            .target = resolved,
            .optimize = optimize,
            .pic = true,
            .strip = strip_dist,
            .link_libc = true,
            .imports = &.{
                .{ .name = "rut", .module = t_rut_mod },
            },
        });
        const lib = b.addLibrary(.{
            .linkage = .dynamic,
            .name = "rut",
            .root_module = t_c_mod,
        });
        const out_dir: std.Build.InstallDir = .{ .custom = b.fmt("dist/lib/{s}", .{triple}) };
        const install = b.addInstallArtifact(lib, .{
            .dest_dir = .{ .override = out_dir },
            .implib_dir = if (resolved.result.os.tag == .windows) .{ .override = out_dir } else .disabled,
            .pdb_dir = .disabled,
            .h_dir = .disabled,
        });
        libs_step.dependOn(&install.step);
    }
}
