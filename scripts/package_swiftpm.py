#!/usr/bin/env python3
from pathlib import Path
import shutil
import tempfile

FOLDER_NAME = "PlayLoader.swiftpm"
BUNDLE_NAME = FOLDER_NAME + ".zip"


def package_swiftpm(src: Path, output_path: Path) -> Path:
    src = src.resolve()
    output_path = output_path.resolve()

    with tempfile.TemporaryDirectory() as tmp_dir:
        tmp_path = Path(tmp_dir)
        staging = tmp_path / FOLDER_NAME
        
        shutil.copytree(
            src,
            staging,
            ignore=shutil.ignore_patterns(".git", ".build", output_path.name),
        )
        
        archive = Path(shutil.make_archive(str(tmp_path / "out"), "zip", root_dir=tmp_path, base_dir=FOLDER_NAME))
        
        output_path.parent.mkdir(parents=True, exist_ok=True)
        archive.replace(output_path)

    return output_path


if __name__ == "__main__":
    workdir = Path.cwd()
    target_out = Path(tempfile.gettempdir()) / BUNDLE_NAME

    print(package_swiftpm(workdir, target_out))