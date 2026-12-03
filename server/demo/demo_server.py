"""Keep the existing hosted and local menu API command working."""

from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from backend.demo_server import main

if __name__ == '__main__':
    main()
