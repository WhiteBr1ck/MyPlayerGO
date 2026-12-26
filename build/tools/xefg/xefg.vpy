import os
import vapoursynth as vs

# Beside it: vsvfx.dll, xefg-worker.exe and Intel's two libraries in "intel".
here = os.path.dirname(os.path.abspath(__file__))
core = vs.core
# In MB, about 40 frames: over it VapourSynth does one thing at a time, and
# the next frame isn't read while the worker is at one.
core.max_cache_size = max(256, video_in.width * video_in.height * video_in.format.bytes_per_sample // 16000)
core.std.LoadPlugin(os.path.join(here, "vsvfx.dll"))
core.vsvfx.Interpolate(
    video_in,
    multi=2,
    worker=os.path.join(here, "xefg-worker.exe"),
    vfx_dir=os.path.join(here, "intel"),
    fps=container_fps,
    attempt=int(user_data),
).set_output()
