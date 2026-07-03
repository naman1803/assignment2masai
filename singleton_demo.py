"""
singleton_demo.py - Task 2.3c

Thread-safe Singleton for DatabaseConnection, using double-checked
locking.

Why the naive version breaks under concurrency:

    class Naive:
        _instance = None
        def get_connection(cls):
            if cls._instance is None:       # check
                cls._instance = Naive()     # act
            return cls._instance

    Say Thread 1 checks _instance, sees None, and gets paused by the OS
    right before it actually assigns the new object. Thread 2 runs, also
    sees _instance as None (Thread 1 hasn't finished yet), and creates
    its own instance too. Now there are two DatabaseConnection objects
    floating around and whichever assignment happens last just silently
    wins - classic check-then-act race condition.

Double-checked locking fixes it by checking again *after* grabbing the
lock, so only the first thread through actually builds the object and
everyone else just sees it's already there.
"""

from __future__ import annotations

import threading


class DatabaseConnection:
    _instance: "DatabaseConnection | None" = None
    _lock = threading.Lock()

    def __init__(self) -> None:
        # blocks anyone from just calling DatabaseConnection() directly
        # once the real singleton already exists
        if DatabaseConnection._instance is not None:
            raise RuntimeError("use get_connection(), don't construct this directly")
        self.connection_id = f"conn-{id(self)}"

    @classmethod
    def get_connection(cls) -> "DatabaseConnection":
        # fast path, no locking - once it exists this is basically free
        if cls._instance is None:
            with cls._lock:
                # check again now that we actually have the lock, since
                # another thread might've beaten us to it while we were
                # waiting to acquire it
                if cls._instance is None:
                    cls._instance = cls.__new__(cls)
                    cls._instance.connection_id = f"conn-{id(cls._instance)}"
        return cls._instance

    def execute(self, query: str) -> str:
        return f"[{self.connection_id}] executed: {query}"


def _demo_concurrent_access() -> None:
    results = []
    results_lock = threading.Lock()

    def worker():
        conn = DatabaseConnection.get_connection()
        with results_lock:
            results.append(conn)

    threads = [threading.Thread(target=worker) for _ in range(50)]
    for t in threads:
        t.start()
    for t in threads:
        t.join()

    unique_ids = {c.connection_id for c in results}
    print(f"threads: {len(threads)}, unique instances created: {len(unique_ids)}")
    assert len(unique_ids) == 1, "more than one instance got created, singleton broken"
    print("good - only one instance, even with 50 threads hitting it at once")


if __name__ == "__main__":
    _demo_concurrent_access()
    db = DatabaseConnection.get_connection()
    print(db.execute("SELECT * FROM students WHERE student_id = 101"))
