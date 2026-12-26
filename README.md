# whyawake

[![preopen: see what this repo runs](https://lxap-dev.github.io/preopen/site/badge.svg)](https://lxap-dev.github.io/preopen/#lxap-dev/whyawake)

**Why did my PC wake up at 3 am? Why does it not go to sleep?** One PowerShell script that tells you, and shows the command that fixes it.

![Example output of whyawake](docs/demo.svg)

<sub>Example data. Your PC shows its own tasks and devices.</sub>

Windows knows the answer, but spreads it over `powercfg`, Event Viewer and Task Scheduler. `whyawake` collects it in one place. It works on **every Windows display language**, because it reads raw values instead of translated text.

It changes nothing. Fixes are printed for you to run yourself.

## Use it

Needs Windows 10 or 11. Paste this into PowerShell:

```powershell
irm https://raw.githubusercontent.com/lxap-dev/whyawake/main/whyawake.ps1 -OutFile "$env:TEMP\whyawake.ps1"
powershell -ExecutionPolicy Bypass -File "$env:TEMP\whyawake.ps1"
```

Open PowerShell **as administrator** to also see which app or driver is blocking sleep right now.

| Option | What it does |
| :-- | :-- |
| `-Last 20` | shows the last 20 wake-ups instead of 5 |
| `-Json` | machine-readable output |

## What it finds

- **Past wake-ups** with time, duration and the device or timer that caused them
- **Scheduled tasks** that are allowed to wake the PC
- **Devices** that are allowed to wake it, such as a mouse or network card
- **Wake timers** that are switched on
- **Automatic sleep** that is switched off
- **Apps and drivers** that keep the PC or screen awake (administrator only)

## Good to know

- Windows does not record a cause for every wake-up. The script then says so instead of guessing.
- Laptops with Modern Standby log differently. The script points you to `powercfg /sleepstudy` for the full history.
- Some scheduled tasks are only visible to administrators.

## Contributing

Wrong or missing cause? [Open an issue](https://github.com/lxap-dev/whyawake/issues). Run the tests with `.\tests\run.ps1`.

[MIT](LICENSE) · made by [Lxap](https://github.com/lxap-dev)
