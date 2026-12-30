#!/usr/bin/env python3
"""Create one private backup of a caller-specified regular config file."""
import argparse, hashlib, os, shutil, tempfile
from pathlib import Path

def backup(source, destination):
    source, destination=Path(source),Path(destination)
    if source.is_symlink() or not source.is_file():
        raise ValueError('source must be an existing regular file, not a symlink')
    if not destination.parent.is_dir():
        raise ValueError('destination parent must exist')
    if destination.exists() or destination.is_symlink():
        raise FileExistsError('refusing to overwrite an existing destination')
    fd, temporary=tempfile.mkstemp(prefix='.config-backup-',dir=destination.parent)
    digest=hashlib.sha256()
    try:
        with os.fdopen(fd,'wb') as out, source.open('rb') as src:
            for chunk in iter(lambda: src.read(65536), b''):
                digest.update(chunk)
                out.write(chunk)
            out.flush(); os.fsync(out.fileno())
        # Atomic no-overwrite publication; the temporary file has mode 0600.
        os.link(temporary,destination)
        return digest.hexdigest()
    finally:
        try: os.unlink(temporary)
        except FileNotFoundError: pass

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source',type=Path)
    parser.add_argument('destination',type=Path)
    args=parser.parse_args()
    try: print('Backup complete; SHA-256:', backup(args.source,args.destination))
    except (OSError,ValueError) as err: parser.error(str(err))

if __name__=='__main__': main()
