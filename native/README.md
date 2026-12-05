# IdleCardShop native core

A GDExtension with the simulation's hot loops. Design notes are in `docs/sdd/native-core.md`.

```
pip install scons
git clone --depth 1 -b godot-4.5-stable https://github.com/godotengine/godot-cpp native/godot-cpp
cd native
scons platform=linux target=template_debug          # editor and tests
scons platform=windows use_mingw=yes target=template_release
```

The libraries go to `desktop/bin/`. After the first build, run `godot --headless --path desktop --import` once so the editor registers the extension.
