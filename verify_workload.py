#!/usr/bin/env python3
"""
verify_workload.py — 真实 Blender Cycles 渲染与按轨光路配置实机校验脚本
用法（容器内或本机 Mac 均可运行）：
  blender --background --python verify_workload.py -- --out /tmp/moying_verify.png
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import time

import bpy


def _configure_cycles_best_device(scene):
    scene.render.engine = "CYCLES"
    prefs = bpy.context.preferences.addons["cycles"].preferences
    chosen = "CPU"
    active = []
    for backend in ("OPTIX", "CUDA", "METAL", "HIP", "ONEAPI"):
        try:
            prefs.compute_device_type = backend
            prefs.get_devices()
            gpus = [d for d in prefs.devices if d.type == backend]
            if gpus:
                for d in prefs.devices:
                    d.use = (d.type == backend)
                chosen = backend
                active = [d.name for d in gpus]
                break
        except Exception:
            continue
    scene.cycles.device = "GPU" if chosen != "CPU" else "CPU"
    return chosen, active


def main():
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default="/tmp/moying_verify_frame.png")
    ap.add_argument("--samples", type=int, default=16)
    ap.add_argument("--res", type=int, default=256)
    args = ap.parse_args(argv)

    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    backend, devices = _configure_cycles_best_device(scene)

    # 搭一个最小真实光追场景（建筑台基 + 日光 + 相机）
    bpy.ops.mesh.primitive_cube_add(size=2.0, location=(0.0, 0.0, 1.0))
    cube = bpy.context.active_object
    mat = bpy.data.materials.new("StoneVerify")
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (0.42, 0.36, 0.30, 1.0)
        bsdf.inputs["Roughness"].default_value = 0.72
    cube.data.materials.append(mat)

    bpy.ops.object.light_add(type="SUN", location=(4.0, -4.0, 8.0))
    sun = bpy.context.active_object
    sun.data.energy = 3.5

    bpy.ops.object.camera_add(location=(4.5, -4.5, 3.2))
    cam = bpy.context.active_object
    direction = cube.location - cam.location
    cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam

    # 应用 arch_outdoor 省钱高速光路参数（关双焦散 + Light Tree + 8/3/4/2/0）
    scene.render.resolution_x = args.res
    scene.render.resolution_y = args.res
    scene.render.resolution_percentage = 100
    scene.cycles.samples = args.samples
    scene.cycles.use_adaptive_sampling = True
    scene.cycles.adaptive_threshold = 0.015
    scene.cycles.max_bounces = 8
    scene.cycles.diffuse_bounces = 3
    scene.cycles.glossy_bounces = 4
    scene.cycles.transmission_bounces = 2
    scene.cycles.transparent_max_bounces = 8
    if hasattr(scene.cycles, "volume_bounces"):
        scene.cycles.volume_bounces = 0
    if hasattr(scene.cycles, "caustics_reflective"):
        scene.cycles.caustics_reflective = False
    if hasattr(scene.cycles, "caustics_refractive"):
        scene.cycles.caustics_refractive = False
    if hasattr(scene.cycles, "use_light_tree"):
        scene.cycles.use_light_tree = True
    scene.cycles.use_denoising = True
    scene.cycles.denoiser = "OPENIMAGEDENOISE"
    scene.cycles.denoising_input_passes = "RGB_ALBEDO_NORMAL"
    scene.render.use_persistent_data = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.filepath = args.out

    t0 = time.time()
    bpy.ops.render.render(write_still=True)
    dt = time.time() - t0

    assert os.path.isfile(args.out), f"未生成输出 PNG: {args.out}"
    with open(args.out, "rb") as f:
        head = f.read(8)
    size = os.path.getsize(args.out)
    assert head == b"\x89PNG\r\n\x1a\n", f"非合法 PNG 文件头: {head!r}"
    assert size > 1024, f"PNG 过小疑似空图: {size} bytes"

    report = {
        "ok": True,
        "blender_version": bpy.app.version_string,
        "backend": backend,
        "devices": devices,
        "elapsed_s": round(dt, 2),
        "output_png": args.out,
        "output_bytes": size,
        "lightpath": {
            "max_bounces": scene.cycles.max_bounces,
            "diffuse": scene.cycles.diffuse_bounces,
            "glossy": scene.cycles.glossy_bounces,
            "transmission": scene.cycles.transmission_bounces,
            "volume": getattr(scene.cycles, "volume_bounces", None),
            "caustics_reflective": getattr(scene.cycles, "caustics_reflective", None),
            "caustics_refractive": getattr(scene.cycles, "caustics_refractive", None),
            "use_light_tree": getattr(scene.cycles, "use_light_tree", None),
        },
    }
    print("MOYING_VERIFY_OK", json.dumps(report, ensure_ascii=False))


if __name__ == "__main__":
    main()
