# pixelart.studio plugins for Godot and Aseprite

You tell your AI which figure you need. It draws it on [pixelart.studio](https://pixelart.studio), with all its animations,
and these plugins bring it to where you work.

![Three animated figures in a Godot scene, and the panel they came from](screenshots/scene.png)

## Godot

Godot 4.2 or newer. Your sprites stand in a panel. Drag one into your scene: it is an `AnimatedSprite2D` with every animation,
stands on its feet where you drop it, and stays sharp.

1. Download [the plugin](https://pixelart.studio/media/pixelart-studio-godot.zip) and unzip it into the folder of your project.
2. Switch it on: Project → Project Settings → Plugins.
3. Press **Sign in** in the panel *pixelart.studio*.
4. Your browser shows a code. If it is the same one, press **Connect**.

Here it lies in [`addons/pixelart_studio`](addons/pixelart_studio).

## Aseprite

Aseprite 1.3 or newer. Each animation is a tag, the colours are in the palette, and you go on drawing.

1. Download [the extension](https://pixelart.studio/media/pixelart-studio.aseprite-extension), double-click it and press **Install**.
2. Open File → pixelart.studio and press **Sign in**. Aseprite asks first: tick *Give full trust to this script*.
3. Your browser shows a code. If it is the same one, press **Connect**.

Here it lies in [`aseprite`](aseprite). `aseprite/build.sh` packs it.

## No figure yet?

Ask your AI for one: "Draw me a knight with idle, walk and attack." Claude, Codex, Cursor and others can do it.
[pixelart.studio/godot](https://pixelart.studio/godot) and [pixelart.studio/aseprite](https://pixelart.studio/aseprite) show how.
It costs nothing.

## Do with it what you like

The code is under The Unlicense: use it, change it, pass it on, sell it. You do not have to name us. The figures your AI draws are
yours.

Much of this code was written with an AI (Claude), tested in Godot 4.2, 4.5 and 4.8 and in Aseprite 1.3.

Something does not work, or could be simpler? [Open an issue](https://github.com/LegoFighter/pixelart-studio-plugins/issues).
The Engine itself is at [pixelart-studio-engine](https://github.com/LegoFighter/pixelart-studio-engine).
