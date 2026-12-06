import os
import sys

if sys.stdout is None:
    sys.stdout = open(os.devnull, "w", encoding="utf-8")
if sys.stderr is None:
    sys.stderr = open(os.devnull, "w", encoding="utf-8")

import uvicorn  # noqa: E402

if __name__ == "__main__":
    uvicorn.run(
        "agent.main:app",
        host="0.0.0.0",
        port=8765,
        log_config=None,
    )
