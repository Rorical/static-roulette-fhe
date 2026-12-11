"""Builds every model of the game and exports each to models/<name>.glb.

    blender -b --factory-startup --python tools/blender/build_models.py

Pass model names after `--` to build only those:

    blender -b --factory-startup --python tools/blender/build_models.py -- cassette room
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import desk_models  # noqa: E402
import item_models  # noqa: E402
import room_model  # noqa: E402
import shapes  # noqa: E402

OUTPUT_DIRECTORY = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "models")
BUILDERS = {**desk_models.BUILDERS, **item_models.BUILDERS, **room_model.BUILDERS}


def main():
    arguments = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    unknown = [name for name in arguments if name not in BUILDERS]
    if unknown:
        print(f"unknown models: {', '.join(unknown)}; known: {', '.join(BUILDERS)}")
        sys.exit(2)
    os.makedirs(OUTPUT_DIRECTORY, exist_ok=True)
    for name in arguments or BUILDERS:
        shapes.new_scene()
        BUILDERS[name]()
        shapes.export(os.path.normpath(os.path.join(OUTPUT_DIRECTORY, f"{name}.glb")))
        print(f"built {name}")


main()
