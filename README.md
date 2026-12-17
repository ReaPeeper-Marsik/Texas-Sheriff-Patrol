# Texas Sheriff Patrol

A 2D patrol game built with [LÖVE (Love2D)](https://love2d.org/). You play as a sheriff patrolling a Texas county: stop traffic violators, chase suspects, deploy spike strips, and respond to calls from dispatch.

## Features

- **Patrol gameplay**: drive around the county, watch for violations, and decide how to handle each situation.
- **Traffic stops**: pull over vehicles, check documents, and issue citations or warnings.
- **Pursuits**: chase fleeing suspects and bring them in safely.
- **Spike strips**: place traps to stop pursuits.
- **Dispatch calls**: respond to incidents reported by the county dispatcher.
- **MDT (Mobile Data Terminal)**: check records and information about people and vehicles.
- **Radio**: listen to other units report what they are doing and where they are, and talk to dispatch.

## Controls

| Key | Action |
| --- | --- |
| `W` `A` `S` `D` | Move / drive |

*Other controls will be listed here as they are finalized.*

## Requirements

- [LÖVE](https://love2d.org/) 11.x (or the version specified in the project)

## Running the Game

### From source

1. Clone the repository:
   ```bash
   git clone https://github.com/YOUR_USERNAME/texas-sheriff-patrol.git
   ```
2. Run the project with LÖVE:
   - Drag the project folder onto the LÖVE executable, or
   - From the project folder, run:
     ```bash
     love .
     ```

### Packaging a `.love` file

Zip the contents of the project folder (the `main.lua` file must be at the root of the archive, not inside a subfolder) and rename the archive to `texas-sheriff-patrol.love`. Then open it with LÖVE.

## Project Structure

```
texas-sheriff-patrol/
├── main.lua
├── conf.lua
└── ...
```

*Update this section to match your actual file layout.*

## Roadmap

- More violation types
- Additional stop types
- Weather and night cycle
- Districts with different traffic patterns
- Case campaign mode
- Upgrades and progression
- Save system and settings menu

## Contributing

Suggestions and bug reports are welcome. Open an issue or submit a pull request.

## License

Specify a license here (for example, MIT). If you do not add one, the code is under default copyright and others cannot legally reuse it.
