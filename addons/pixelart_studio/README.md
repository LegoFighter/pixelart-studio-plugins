# pixelart.studio for Godot

You tell your AI which figure you need, and it draws it on [pixelart.studio](https://pixelart.studio/godot). This plugin
brings it into your project: a scene with all its animations, ready to drag into your game.

Godot 4.2 or newer.

## Begin

1. Switch the plugin on: **Project → Project Settings → Plugins**.
2. Press **Sign in** in the panel *pixelart.studio*, on the right.
3. Your browser shows a code. If it is the same one, press **Connect**.
4. Drag a picture from the panel into your scene.

No figure yet? Ask your AI for one. Claude, Codex, Cursor and others can do it; [pixelart.studio/godot](https://pixelart.studio/godot)
shows how. It costs nothing.

## What you get

Each figure is a folder under `res://pixelart/`, made of ordinary Godot files:

- `knight.tscn`: an `AnimatedSprite2D`. It stands on its feet where you drop it, and its pixels stay sharp.
- `knight.tres`: its `SpriteFrames`, with every animation, its speed and whether it repeats.
- `knight.png`: the picture with all the frames.

In a script, `$Knight.play("walk_right")` plays another animation.

When your AI changes a figure, the panel offers **Update**. A file you changed yourself is never replaced without asking.
Your game does not need the plugin: take it out, and the figures stay.

## What it talks to

Only `https://pixelart.studio`: to sign in, to list your sprites and to fetch them. The key it signs in with lies beside the
settings of your editor and not in your project, so it never goes along with your game.

## Licence

The Unlicense: do with it what you like. The text is in `LICENSE`. The figures your AI draws are yours.
