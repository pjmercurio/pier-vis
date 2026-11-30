"""
Programmatic capture of the latest frame from the Scripps Pier Underwater
Live Webcam, via the HDOnTap player's own "Snapshot" control.

WHY BROWSER AUTOMATION, NOT A DIRECT URL:
HDOnTap serves the underlying video as tokenized/session-based streaming,
not a stable public JPEG endpoint. The og:image "thumbnail" URL on the
stream page is not confirmed to be live-refreshed. The "Snapshot" button
in the player is the one public, user-facing path that is guaranteed to
reflect the actual current frame, because it drives an in-page JS capture
off the live <video> element and hands back a real downloadable image.

HOW TO DEBUG SELECTORS:
I could not render the live page from my end, so the CSS/text selectors
below are best-guesses based on common video-player and HDOnTap markup
patterns. Run this file directly with headless=False first:

    python snapshot.py --show

Watch where it gets stuck, open the same page in your own browser's dev
tools, right-click the relevant element -> Copy -> Copy selector, and
swap that string into the corresponding _SELECTORS entry below.
"""

from __future__ import annotations

import argparse
import logging
from pathlib import Path
from typing import Optional

from playwright.sync_api import Page, TimeoutError as PWTimeout, sync_playwright

STREAM_URL = "https://hdontap.com/stream/018408/scripps-pier-underwater-live-webcam/"

logger = logging.getLogger(__name__)

# Centralized so you only have to edit one place while debugging.
_SELECTORS = {
    "overlay_dismiss": [
        "text=Accept",
        "text=I Accept",
        "[aria-label='Close']",
        ".modal-close",
        ".ad-blocker-modal button",
    ],
    "offline_markers": [
        "text=camera is down",
        "text=network outage",
        "text=OFFLINE",
    ],
    "play_button": [
        "button[aria-label='Play']",
        ".vjs-big-play-button",
    ],
    "snapshot_button": [
        "text=Snapshot",
        "[aria-label='Snapshot']",
        "button:has-text('Snapshot')",
    ],
    "snapshot_modal_download": [
        "text=Download",
        "button:has-text('Download')",
        "a:has-text('Download')",
    ],
}


class SnapshotCaptureError(RuntimeError):
    """Raised when we can't get a fresh snapshot end-to-end.

    Kept distinct from generic exceptions so the Flask layer can turn
    this into a clean JSON error response instead of a stack trace.
    """


def capture_latest_frame(
    save_path: str | Path,
    *,
    headless: bool = True,
    timeout_ms: int = 30_000,
) -> Path:
    """Drive the browser through the full snapshot flow and save the result.

    Steps: load stream page -> dismiss overlays -> confirm not reported
    offline -> ensure video is playing -> click Snapshot -> follow to the
    resulting snapshot page (same-tab nav or new tab) -> pull the real
    image URL out of it -> download it to save_path.

    Raises SnapshotCaptureError with a specific, human-readable reason
    on failure at any step.
    """
    save_path = Path(save_path)

    with sync_playwright() as p:
        browser = p.chromium.launch(
            headless=headless,
            args=["--autoplay-policy=no-user-gesture-required"],
        )
        context = browser.new_context(
            viewport={"width": 1280, "height": 800}, accept_downloads=True
        )
        page = context.new_page()

        console_messages: list[str] = []
        page.on("console", lambda msg: console_messages.append(f"[{msg.type}] {msg.text}"))
        page.on("pageerror", lambda exc: console_messages.append(f"[pageerror] {exc}"))

        try:
            page.goto(STREAM_URL, wait_until="domcontentloaded", timeout=timeout_ms)

            _dismiss_overlays(page)

            if _stream_reports_offline(page):
                raise SnapshotCaptureError(
                    "Stream page currently reports the camera is offline."
                )

            _ensure_playing(page, timeout_ms)

            # Let a few real frames play through before snapshotting, so
            # we don't grab a black/loading first frame.
            page.wait_for_timeout(3000)

            _click_snapshot_and_download(page, save_path, timeout_ms)

        except SnapshotCaptureError as e:
            _dump_debug_info(page, save_path, console_messages, e)
            raise
        finally:
            context.close()
            browser.close()

    logger.info("Saved snapshot to %s", save_path)
    return save_path


def _dump_debug_info(
    page: Page, save_path: Path, console_messages: list[str], error: Exception
) -> None:
    """Best-effort capture of what the headless browser was actually
    seeing at the moment of failure - a screenshot, the browser's own
    console/error output, and the <video> element's own error state.
    Written next to save_path so it's easy to find after an unattended
    (e.g. cron) run. Never raises - a debug dump failing shouldn't mask
    the original error.
    """
    debug_dir = save_path.parent / "debug"
    try:
        debug_dir.mkdir(parents=True, exist_ok=True)
        page.screenshot(path=str(debug_dir / "failure.png"))
    except Exception:
        logger.warning("Could not capture debug screenshot.")

    try:
        video_state = page.evaluate(
            """() => {
                const v = document.querySelector('video');
                if (!v) return null;
                return {
                    paused: v.paused,
                    readyState: v.readyState,
                    networkState: v.networkState,
                    currentSrc: v.currentSrc,
                    errorCode: v.error ? v.error.code : null,
                    errorMessage: v.error ? v.error.message : null,
                };
            }"""
        )
    except Exception:
        video_state = "<could not evaluate video state>"

    log_path = debug_dir / "failure.log"
    try:
        log_path.write_text(
            f"Error: {error}\n\nVideo element state: {video_state}\n\n"
            f"Console/page messages:\n" + "\n".join(console_messages)
        )
    except Exception:
        logger.warning("Could not write debug log.")

    logger.error(
        "Capture failed: %s | video_state=%s | screenshot/log written to %s",
        error,
        video_state,
        debug_dir,
    )


def _try_click_any(page: Page, selectors: list[str], timeout_ms: int = 1500) -> bool:
    for selector in selectors:
        try:
            page.locator(selector).first.click(timeout=timeout_ms)
            return True
        except PWTimeout:
            continue
    return False


def _dismiss_overlays(page: Page) -> None:
    """Best-effort dismissal of ad/consent modals that would block clicks."""
    _try_click_any(page, _SELECTORS["overlay_dismiss"])


def _stream_reports_offline(page: Page) -> bool:
    for selector in _SELECTORS["offline_markers"]:
        try:
            if page.locator(selector).count() > 0:
                return True
        except Exception:
            continue
    return False


def _ensure_playing(page: Page, timeout_ms: int) -> None:
    video = page.locator("video").first
    try:
        video.wait_for(state="visible", timeout=timeout_ms)
    except PWTimeout as e:
        raise SnapshotCaptureError(
            "No <video> element appeared - the player may not have loaded "
            "(check for a consent wall or slow network)."
        ) from e

    is_paused = page.evaluate("document.querySelector('video')?.paused ?? true")
    if is_paused:
        clicked = _try_click_any(page, _SELECTORS["play_button"], timeout_ms=2000)
        if not clicked:
            # Fall back to clicking the video element itself.
            try:
                video.click(timeout=2000)
            except PWTimeout:
                pass

    try:
        page.wait_for_function(
            "document.querySelector('video') && !document.querySelector('video').paused",
            timeout=timeout_ms,
        )
    except PWTimeout as e:
        raise SnapshotCaptureError(
            "Clicked play but the video never started - selector for the "
            "play button probably needs updating (see _SELECTORS)."
        ) from e


def _click_snapshot_and_download(page: Page, save_path: Path, timeout_ms: int) -> None:
    """Click Snapshot, wait for the "Your Snapshot" modal, and capture the
    file from its DOWNLOAD button via Playwright's download interception.

    Using expect_download rather than scraping an <img src> works whether
    the modal's image is a client-side blob/data URL (captured straight
    off the <video> canvas) or a normal hosted file - either way, we just
    catch whatever the browser actually downloads.
    """
    snapshot_button = None
    for selector in _SELECTORS["snapshot_button"]:
        loc = page.locator(selector).first
        try:
            loc.wait_for(state="visible", timeout=2000)
            snapshot_button = loc
            break
        except PWTimeout:
            continue

    if snapshot_button is None:
        raise SnapshotCaptureError(
            "Couldn't find a 'Snapshot' control on the page - update "
            "_SELECTORS['snapshot_button'] after inspecting the live DOM."
        )

    try:
        snapshot_button.click(timeout=timeout_ms)
    except PWTimeout as e:
        raise SnapshotCaptureError("Clicking Snapshot timed out.") from e

    try:
        page.locator("text=Your Snapshot").first.wait_for(
            state="visible", timeout=timeout_ms
        )
    except PWTimeout as e:
        raise SnapshotCaptureError(
            "Clicked Snapshot but the 'Your Snapshot' modal never "
            "appeared - the site's modal markup may have changed."
        ) from e

    download_button = None
    for selector in _SELECTORS["snapshot_modal_download"]:
        loc = page.locator(selector).first
        try:
            loc.wait_for(state="visible", timeout=2000)
            download_button = loc
            break
        except PWTimeout:
            continue

    if download_button is None:
        raise SnapshotCaptureError(
            "Snapshot modal appeared but couldn't find its DOWNLOAD button."
        )

    try:
        with page.expect_download(timeout=timeout_ms) as download_info:
            download_button.click(timeout=timeout_ms)
    except PWTimeout as e:
        raise SnapshotCaptureError(
            f"Clicked DOWNLOAD but no download event fired within "
            f"{timeout_ms}ms."
        ) from e

    save_path.parent.mkdir(parents=True, exist_ok=True)
    download_info.value.save_as(save_path)


def _main() -> None:
    logging.basicConfig(level=logging.INFO, format="%(levelname)s: %(message)s")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--out", default="latest_frame.jpg", help="Where to save the captured image."
    )
    parser.add_argument(
        "--show",
        action="store_true",
        help="Run with a visible browser window instead of headless, for debugging.",
    )
    args = parser.parse_args()

    out_path = capture_latest_frame(args.out, headless=not args.show)
    print(f"Saved to {out_path}")


if __name__ == "__main__":
    _main()