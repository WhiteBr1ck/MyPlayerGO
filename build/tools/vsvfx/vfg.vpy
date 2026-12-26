import os
import vapoursynth as vs

here = os.path.dirname(os.path.abspath(__file__))
core = vs.core
# In MB, about 40 frames: over it VapourSynth does one thing at a time, and
# the next frame isn't read while the worker is at one.
core.max_cache_size = max(256, video_in.width * video_in.height * video_in.format.bytes_per_sample // 16000)
core.std.LoadPlugin(os.path.join(here, "vsvfx.dll"))
core.vsvfx.Interpolate(
    video_in,
    multi=int(user_data),
    worker=os.path.join(here, "vfg-worker.exe"),
    vfx_dir=os.path.join(os.path.dirname(here), "nvidia-vfx", "nvvfx", "libs"),
    fps=container_fps,
).set_output()
