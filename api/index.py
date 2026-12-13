"""The server on Vercel. vercel.json sends the sign-in, payment, AI and owner addresses here;
everything else is the download page in website/.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "server"))

from app import app  # noqa: E402  (Vercel serves the name `app`)
