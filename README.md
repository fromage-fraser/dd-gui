# DD_GUI

DD_GUI is the [Mudlet](https://www.mudlet.org/) interface for [Dragons Domain](https://www.dragons-domain.org/). It puts the room map, character sheet, inventory, quests and channel conversations alongside the game's main text. Room and combat art follow what your character sees; the compass and keyboard controls use the exits the game reports.

**[Read the DD-GUI Dev Guidebook](docs/DD-GUI-Dev-Guidebook.adoc)** for a tour of the source, how game events reach the screen, and how to test, troubleshoot and release changes.

## Try the GUI

Create a Mudlet profile and connect to **`dragons-domain.org` on port `8888`**. The GUI normally installs on connection; artwork and sounds download in the background after login. Type `ddguiversion` at the Mudlet prompt to check the installed version.

To try speedwalking, enter `ddmap go 3713` from Sanctuary in Mud School. You should walk north and then east. Use `ddmap go 3721` to return or `ddmap stop` to interrupt a walk. Type `help gui` in the game for more commands.

If automatic installation isn't available, enter this at the same prompt:

```lua
lua installPackage("https://www.dragons-domain.org/main/gui/DD_GUI.mpackage")
```

## Start developing

1. Install Git and Mudlet. For the standalone tests, install Lua 5.1. For package work, install Java and [Muddler](https://github.com/demonnic/muddler/wiki/Installation#basic-installation) and put its `muddle` command on your PATH.
2. Clone the repo and run a first test from its root:

   ```sh
   git clone https://github.com/fromage-fraser/dd-gui.git
   cd dd-gui
   lua tests/comms-layout.lua
   ```

   Expect `Comms layout tests passed`. No game login or publishing credentials are needed for this test.

3. Open [the GUI scripts](src/scripts/DD) in your editor. A good first example is [ChannelConsole.lua](src/scripts/DD/ChannelConsole.lua): its tab-switching code is what you just tested. Use a separate Mudlet profile for interactive experiments.

The [guidebook](docs/DD-GUI-Dev-Guidebook.adoc) covers the full test suite and the maintainer release workflow. The package build helper **uploads to production**; it isn't a local preview command.
