# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
import hashlib

from core import emit, main, open_folder, parser


def clean():
    p = parser()
    actions = p.add_mutually_exclusive_group()
    actions.add_argument(
        "--confirm", action="store_true", help="Remove only the managed media copy"
    )
    actions.add_argument("--folder-preview", action="store_true")
    actions.add_argument(
        "--remove-folder",
        metavar="ID",
        help="Remove all registered evidence using the ID from --folder-preview",
    )
    a = p.parse_args()
    root = a.folder
    m = open_folder(root)
    media = root / m["facts"]["media"]
    whole = a.folder_preview or a.remove_folder is not None
    if not media.name.startswith("video."):
        raise ValueError("Not a managed copy")
    if media.exists() or not whole:
        with media.open("rb") as file:
            if hashlib.file_digest(file, "sha256").hexdigest() != m["sha256"]:
                raise ValueError("Media changed; refusing deletion")
    if not whole:
        if a.confirm:
            media.unlink()
        return emit(
            {
                "media": m["facts"]["media"],
                "removed": a.confirm,
                "note": "Only the media copy; pictures, measurements and writing remain. Pass --confirm to remove.",
            }
        )
    if (
        not root.name
        or root.name == ".."
        or root.resolve() in [root.cwd(), *root.cwd().parents]
    ):
        raise ValueError("Expected a separate evidence directory")
    owned = set((root / ".reav-files").read_text(encoding="utf8").splitlines()) | {
        ".reav-files"
    }
    dirs = [root / d for d in ("media", "sheets", "measures", "frames")]
    files = []
    for item in root.rglob("*"):
        if item in dirs and item.is_dir() and not item.is_mount():
            continue
        if (
            not item.is_file()
            or item.stat().st_nlink != 1
            or item.relative_to(root).as_posix() not in owned
        ):
            raise ValueError("Unrelated or linked content; refusing folder removal")
        files.append(item)
    digest = hashlib.sha256(str(root.resolve()).encode())
    for item in [root, *sorted(d for d in dirs if d.exists()), *sorted(files)]:
        stat = item.stat()
        identity = (
            str(item.relative_to(root)),
            stat.st_dev,
            stat.st_ino,
            stat.st_size,
            stat.st_mtime_ns,
            stat.st_ctime_ns,
        )
        digest.update(repr(identity).encode())
    token = digest.hexdigest()[:16]
    if a.folder_preview:
        return emit(
            {
                "folder": str(root.resolve()),
                "files": len(files),
                "id": token,
                "note": "Deletes all registered files including writing, captions and frames. Only on explicit request: --remove-folder ID",
            }
        )
    if a.remove_folder != token:
        raise ValueError("Folder or ID changed; preview again")
    # Never recursively delete entries that appeared after inspection.
    for file in files:
        file.unlink()
    for directory in dirs:
        if directory.exists():
            directory.rmdir()
    root.rmdir()
    emit({"removed": True, "files": len(files)})


main(clean)
