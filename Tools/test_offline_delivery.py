"""Run Mineki's capture and delivery phases in separate simulator app processes."""

import argparse
from http.server import HTTPServer
from pathlib import Path
import plistlib
import subprocess
import threading
import uuid

from mock_anki import Collection, DEFAULT_CATALOG, Handler


ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("simulator_id", help="UDID of an available iOS simulator")
    parser.add_argument("--manual", action="store_true", help="Use recorded pronunciation")
    args = parser.parse_args()
    destination = ["-destination", f"platform=iOS Simulator,id={args.simulator_id}"]
    derived = ROOT / ".build" / "offline-delivery"
    subprocess.run([
        "xcodebuild", "-quiet", "-project", str(ROOT / "Apps/Mineki/Mineki.xcodeproj"),
        "-scheme", "Mineki", *destination, "-derivedDataPath", str(derived),
        "MINEKI_BUNDLE_ID=com.cehrlich.mineki.OfflineDeliveryTest", "build-for-testing",
    ], check=True)
    products = derived / "Build/Products"
    manifest = max(products.glob("Mineki_iphonesimulator*.xctestrun"), key=lambda p: p.stat().st_mtime)
    plan = plistlib.loads(manifest.read_bytes())
    run = str(uuid.uuid4())
    # __TESTROOT__ in Xcode's manifest resolves relative to the manifest itself.
    test_run = products / f"{run}.xctestrun"

    def phase(name, port):
        print(f"Running {name} in a fresh app process", flush=True)
        plan["MinekiTests"]["EnvironmentVariables"].update(
            MINEKI_TEST_PHASE=name, MINEKI_TEST_PORT=str(port), MINEKI_TEST_RUN=run,
            MINEKI_TEST_MANUAL="1" if args.manual else "0")
        test_run.write_bytes(plistlib.dumps(plan))
        try:
            subprocess.run([
                "xcodebuild", "test-without-building", "-xctestrun", str(test_run),
                *destination, "-only-testing:MinekiTests/OfflineDeliveryTests",
                "-parallel-testing-enabled", "NO",
            ], check=True)
        finally:
            test_run.unlink(missing_ok=True)

    # Reserve a loopback port but don't listen until capture has ended.
    with HTTPServer(("127.0.0.1", 0), Handler, bind_and_activate=False) as server:
        server.server_bind()
        phase("capture", server.server_port)
        server.collection = Collection(DEFAULT_CATALOG)
        server.collection.fault = "afterAdd"
        server.key = "test-only"
        server.quiet = True
        server.server_activate()
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            phase("deliver", server.server_port)
        finally:
            server.shutdown()
            thread.join()
        if len(server.collection.notes) != 1:
            raise RuntimeError("Expected one note. Check that both test phases ran.")
        print("Verified offline capture, restart, media and exactly one note after retry.")


if __name__ == "__main__":
    main()
