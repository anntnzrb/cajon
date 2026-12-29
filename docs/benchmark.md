# Benchmark

`bench` measures a window manager from outside, so the same code measures every one of them:

```bash
swift run -c release bench cajon
swift run -c release bench aerospace
```

It opens 20 windows of its own, puts half of them in each of two workspaces, and switches 200 times. Do not use the Mac meanwhile. Run one manager at a time.

| Line | Meaning |
| --- | --- |
| `until in place` | From the start of the command until the window server shows every window where it must be. **Compare this one** |
| `command alone` | Until the command returns. A manager can answer before the windows have moved |
| `processor time` | Used by the manager for 100 switches |
| `memory` | The footprint, which leaves out the system code that every program shares |

## Rules for a fair comparison

- Use the same Mac, the same number of windows, and the same version of macOS.
- Turn off animations and tiling. Write down what the other manager does besides switching.
- Run several rounds in a random order.
- Publish the versions, the settings, and the results that cajon loses.

## Results

None yet. The first comparison needs a Mac where cajon has permission to control other apps. Measurements of the language alone are in [research/16-benchmark.md](research/16-benchmark.md).
