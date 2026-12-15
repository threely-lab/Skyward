import re
import sys


def resolve_version(base, tags, run_number):
    match = re.fullmatch(r'(\d+)\.(\d+)\.(\d+)\.(\d+)(?:-rust)?', base)
    if not match:
        raise ValueError('version must be X.Y.Z.N or X.Y.Z.N-rust')
    requested = tuple(map(int, match.groups()))
    published = []
    for tag in tags:
        match = re.fullmatch(
            r'(?:refs/tags/)?(?:rust-test-|v)(\d+)\.(\d+)\.(\d+)\.(\d+)'
            r'(?:-test\.\d+)?(?:-rust)?',
            tag.strip(),
        )
        if match and ('-rust' in tag or 'rust-test-' in tag):
            published.append(tuple(map(int, match.groups())))
    highest = max(published, default=None)
    major, minor, patch, revision = requested
    if highest is not None and highest >= requested:
        major, minor, patch, revision = highest
        revision += 1
    patch += revision // 100
    revision %= 100
    return f'{major}.{minor}.{patch}.{revision}-test.{int(run_number)}-rust'


if __name__ == '__main__':
    print(resolve_version(sys.argv[1], sys.stdin, sys.argv[2]))
