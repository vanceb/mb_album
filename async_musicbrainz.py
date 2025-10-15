import musicbrainzngs
import requests
import os
import time
from typing import Optional, Dict, Any, List
from rate_limiter import AdaptiveRateLimiter
from version import VERSION

# User agent configuration
REPO_NAME = "musicbrainz-barcode-lookup"
CONTACT = "vance@axxe.co.uk"

class RateLimitedMusicBrainz:
    """
    Rate-limited wrapper around MusicBrainz API that respects their limits
    and implements adaptive backoff on 503 errors.
    """

    def __init__(self, rate_limiter: AdaptiveRateLimiter):
        self.rate_limiter = rate_limiter

        # Initialize MusicBrainz client
        musicbrainzngs.set_useragent(REPO_NAME, VERSION, CONTACT)

    def lookup_by_barcode(self, barcode: str) -> Optional[Dict[str, Any]]:
        """
        Look up a release by barcode with rate limiting and error handling.
        Returns the same format as MusicBrainzBarcodeLookup.lookup_by_barcode()
        """
        self.rate_limiter.wait_if_needed()

        try:
            # Search for releases by barcode
            result = musicbrainzngs.search_releases(barcode=barcode)

            if result.get('release-list'):
                release = result['release-list'][0]
                mbid = release['id']

                # Get full release info with release groups
                full_release = musicbrainzngs.get_release_by_id(mbid, includes=['release-groups'])

                self.rate_limiter.on_request_success()

                return {
                    'release': release,
                    'full_release': full_release['release']
                }
            else:
                self.rate_limiter.on_request_success()
                return None

        except musicbrainzngs.WebServiceError as e:
            if hasattr(e, 'code') and e.code == 503:
                self.rate_limiter.on_503_error()
                raise ServiceUnavailableError(f"MusicBrainz service unavailable: {e}")
            else:
                self.rate_limiter.on_other_error()
                raise MusicBrainzError(f"MusicBrainz API error: {e}")
        except Exception as e:
            self.rate_limiter.on_other_error()
            raise MusicBrainzError(f"Unexpected error: {e}")

    def get_track_names(self, mbid: str) -> Optional[List[str]]:
        """
        Get track names for a release MBID with rate limiting.
        """
        self.rate_limiter.wait_if_needed()

        try:
            # Request the release with recordings included
            result = musicbrainzngs.get_release_by_id(mbid, includes=["recordings"])
            tracks = []

            # Extract track names from medium list
            mediums = result['release'].get('medium-list', [])
            for medium in mediums:
                for track in medium.get('track-list', []):
                    title = track.get('recording', {}).get('title')
                    if title:
                        tracks.append(title)

            self.rate_limiter.on_request_success()
            return tracks

        except musicbrainzngs.WebServiceError as e:
            if hasattr(e, 'code') and e.code == 503:
                self.rate_limiter.on_503_error()
                raise ServiceUnavailableError(f"MusicBrainz service unavailable: {e}")
            else:
                self.rate_limiter.on_other_error()
                raise MusicBrainzError(f"MusicBrainz API error: {e}")
        except Exception as e:
            self.rate_limiter.on_other_error()
            raise MusicBrainzError(f"Unexpected error: {e}")

    def get_release_group_and_related_releases(self, mbid: str) -> Dict[str, Any]:
        """
        Get release group ID and other releases in the same group.
        Returns dict with 'release_group_id' and 'related_releases' (list of MBIDs).
        """
        self.rate_limiter.wait_if_needed()

        try:
            # Get release with release group info
            result = musicbrainzngs.get_release_by_id(mbid, includes=["release-groups"])
            release = result.get('release', {})
            release_group = release.get('release-group', {})
            release_group_id = release_group.get('id')

            if not release_group_id:
                self.rate_limiter.on_request_success()
                return {'release_group_id': None, 'related_releases': []}

            print(f"[COVER ART] Found release group: {release_group_id}")

            # Get other releases in the same group
            self.rate_limiter.wait_if_needed()
            group_result = musicbrainzngs.browse_releases(release_group=release_group_id, limit=10)
            related_releases = []

            for rel in group_result.get('release-list', []):
                rel_mbid = rel.get('id')
                if rel_mbid and rel_mbid != mbid:  # Exclude the original release
                    related_releases.append(rel_mbid)

            print(f"[COVER ART] Found {len(related_releases)} related releases in group")

            self.rate_limiter.on_request_success()
            return {
                'release_group_id': release_group_id,
                'related_releases': related_releases
            }

        except musicbrainzngs.WebServiceError as e:
            if hasattr(e, 'code') and e.code == 503:
                self.rate_limiter.on_503_error()
                raise ServiceUnavailableError(f"MusicBrainz service unavailable: {e}")
            else:
                self.rate_limiter.on_other_error()
                print(f"[COVER ART] Error getting release group: {e}")
                return {'release_group_id': None, 'related_releases': []}
        except Exception as e:
            self.rate_limiter.on_other_error()
            print(f"[COVER ART] Unexpected error getting release group: {e}")
            return {'release_group_id': None, 'related_releases': []}

    def _check_disk_space(self, folder: str) -> str:
        """Check available disk space for debugging"""
        try:
            import shutil
            total, used, free = shutil.disk_usage(folder)
            free_mb = free // (1024 * 1024)
            return f"{free_mb}MB free"
        except Exception:
            return "unknown"

    def _log_permanent_failure(self, barcode: str, mbid: str, reason: str):
        """Log permanent failures to CSV file for tracking"""
        import csv
        from datetime import datetime

        # Get data path from environment
        data_path = os.getenv('DATA_PATH', '.')
        failed_file = os.path.join(data_path, 'failed-permanently.csv')

        try:
            file_exists = os.path.exists(failed_file)

            with open(failed_file, 'a', newline='', encoding='utf-8') as f:
                writer = csv.writer(f)

                # Write header if file is new
                if not file_exists:
                    writer.writerow(['Timestamp', 'Barcode', 'MBID', 'Reason', 'Component'])
                    print(f"[PERMANENT FAILURE] Created new file: {failed_file}")

                # Write the failure data
                timestamp = datetime.now().isoformat()
                writer.writerow([timestamp, barcode, mbid, reason, 'cover_art'])
                print(f"[PERMANENT FAILURE] Logged to {failed_file}: {barcode} - {reason}")

        except Exception as e:
            print(f"[PERMANENT FAILURE ERROR] Could not log failure to CSV: {e}")
            import traceback
            traceback.print_exc()

    def _download_cover_art_image(self, mbid: str, barcode: str, folder: str, suffix: str = "", skip_if_exists: bool = True) -> bool:
        """
        Internal method to download a single cover art image.

        Args:
            mbid: MusicBrainz release ID
            barcode: Barcode for filename
            folder: Destination folder
            suffix: Filename suffix (e.g., "", "-rg", "-1", "-2")
            skip_if_exists: If True, skip download if file already exists (default True)

        Returns:
            True if successful download OR file already exists, False if no cover available
        """
        dest_path = os.path.join(folder, f"{barcode}{suffix}.jpg")

        # Check if file already exists (only skip if requested)
        if skip_if_exists and os.path.exists(dest_path):
            file_size = os.path.getsize(dest_path)
            if file_size > 0:
                print(f"[COVER ART] File already exists: {dest_path} ({file_size} bytes)")
                return True

        # Retry logic with exponential backoff
        max_retries = 3
        image_data = None

        for attempt in range(max_retries + 1):
            try:
                # Apply rate limiter
                self.rate_limiter.wait_if_needed()

                # Download image
                image_data = musicbrainzngs.get_image_front(mbid)
                self.rate_limiter.on_request_success()

                if not image_data:
                    return False

                break

            except musicbrainzngs.ResponseError as e:
                if e.cause.code == 404:
                    # No cover art available for this MBID
                    return False
                else:
                    self.rate_limiter.on_503_error()
                    if attempt >= max_retries:
                        return False
                    time.sleep(2 ** attempt)
                    continue
            except Exception as e:
                self.rate_limiter.on_503_error()
                if attempt >= max_retries:
                    print(f"[COVER ART ERROR] Failed after {max_retries} retries: {e}")
                    return False
                time.sleep(2 ** attempt)
                continue

        # Write image data to file
        if image_data:
            try:
                with open(dest_path, "wb") as f:
                    f.write(image_data)

                if os.path.exists(dest_path) and os.path.getsize(dest_path) > 0:
                    print(f"[COVER ART SUCCESS] Downloaded to {dest_path} ({len(image_data)} bytes)")
                    return True
                return False

            except IOError as e:
                print(f"[COVER ART ERROR] File write failed: {e}")
                return False

        return False

    def download_cover_art(self, mbid: str, barcode: str, folder: str = "coverart", try_related: bool = True) -> bool:
        """
        Download cover art for a release MBID using smart fallback strategy.

        Strategy:
        1. Try direct release MBID -> <barcode>.jpg
        2. If failed, try release group (try cover art for release group ID)
        3. If failed, try related releases -> <barcode>-1.jpg, <barcode>-2.jpg, etc.

        Args:
            mbid: MusicBrainz release ID
            barcode: Barcode for filename
            folder: Destination folder
            try_related: If True, try release group and related releases on failure

        Returns:
            bool: True if at least one NEW cover art was downloaded, False otherwise
        """
        import sys
        from datetime import datetime
        import glob

        timestamp = datetime.now().strftime("%H:%M:%S")
        print(f"[COVER ART {timestamp}] Starting smart download for barcode={barcode}, mbid={mbid}")
        print(f"[COVER ART DEBUG] Working directory: {os.getcwd()}")
        print(f"[COVER ART DEBUG] Target folder: {folder} -> {os.path.abspath(folder)}")
        print(f"[COVER ART DEBUG] Try related releases: {try_related}")

        try:
            os.makedirs(folder, exist_ok=True)
            print(f"[COVER ART] Folder ensured: {folder}")
        except Exception as e:
            print(f"[COVER ART ERROR] Failed to create folder: {e}")
            return False

        # Track what files existed BEFORE this download attempt
        existing_files_before = set(glob.glob(os.path.join(folder, f"{barcode}*.jpg")))
        print(f"[COVER ART DEBUG] Files before download: {len(existing_files_before)}")

        found_any = False

        # Step 1: Try direct release MBID
        print(f"[COVER ART] Step 1: Trying direct release MBID")
        if self._download_cover_art_image(mbid, barcode, folder, "", skip_if_exists=False):
            print(f"[COVER ART SUCCESS] Direct release cover art found")
            found_any = True
            if not try_related:
                # Check if we actually downloaded something new
                existing_files_after = set(glob.glob(os.path.join(folder, f"{barcode}*.jpg")))
                new_files = existing_files_after - existing_files_before
                if new_files:
                    print(f"[COVER ART] Downloaded {len(new_files)} new file(s)")
                    return True
                else:
                    print(f"[COVER ART] File already existed, no new download")
                    return False

        # If direct failed or we want alternatives, try release group and related releases
        if try_related and not found_any:
            try:
                # Step 2: Get release group and related releases
                print(f"[COVER ART] Step 2: Fetching release group and related releases")
                related_info = self.get_release_group_and_related_releases(mbid)
                release_group_id = related_info.get('release_group_id')
                related_releases = related_info.get('related_releases', [])

                # Step 3: Try release group cover art (note: release groups usually don't have cover art, skip for now)
                # The release group itself typically doesn't have cover art in the Cover Art Archive

                # Step 4: Try related releases (limit to first 5)
                if related_releases:
                    print(f"[COVER ART] Step 3: Trying {min(5, len(related_releases))} related releases")
                    for idx, related_mbid in enumerate(related_releases[:5]):
                        suffix = f"-{idx + 1}"
                        print(f"[COVER ART] Trying related release {idx + 1}: {related_mbid}")
                        if self._download_cover_art_image(related_mbid, barcode, folder, suffix):
                            print(f"[COVER ART SUCCESS] Related release {idx + 1} cover art found")
                            found_any = True

            except Exception as e:
                print(f"[COVER ART] Error trying related releases: {e}")

        # Check if we downloaded any NEW files
        existing_files_after = set(glob.glob(os.path.join(folder, f"{barcode}*.jpg")))
        new_files = existing_files_after - existing_files_before

        # Check if primary cover exists
        primary_cover = os.path.join(folder, f"{barcode}.jpg")
        primary_exists = os.path.exists(primary_cover)

        # Check if ANY cover files exist (including alternatives from previous downloads)
        has_any_covers = len(existing_files_after) > 0

        # Determine success based on: new downloads OR found any covers (even if they existed before)
        if new_files:
            print(f"[COVER ART] Successfully downloaded {len(new_files)} new cover file(s)")
        elif found_any:
            print(f"[COVER ART] Cover files already exist from previous download")
        elif has_any_covers:
            print(f"[COVER ART] Found {len(existing_files_after)} existing cover file(s) on disk")
        else:
            print(f"[COVER ART] No cover art available from any source")
            self._log_permanent_failure(barcode, mbid, "No cover art from direct or related releases")
            return False

        # If we have any covers (new or existing) but no primary, create primary from first alternative
        if not primary_exists:
            # Find the first alternative that actually exists (might not be -1 if it had no cover)
            alternative_pattern = os.path.join(folder, f"{barcode}-*.jpg")
            alternatives = sorted(glob.glob(alternative_pattern))

            if alternatives:
                first_available = alternatives[0]
                import shutil
                shutil.copy2(first_available, primary_cover)
                print(f"[COVER ART] Copied {os.path.basename(first_available)} as primary cover: {barcode}.jpg")
                # Successfully created primary from alternative - return True
                return True
            else:
                # This shouldn't happen if found_any is True, but handle it
                print(f"[COVER ART ERROR] Found covers but no files exist on disk")
                return False

        # Primary exists - always return True (cover art is available)
        # The album should be removed from no-coverart list regardless of whether
        # the cover was just downloaded or already existed
        if new_files:
            print(f"[COVER ART] Primary cover exists and new files downloaded")
        else:
            print(f"[COVER ART] Primary cover already exists, no new downloads needed")
        return True


class MusicBrainzError(Exception):
    """Base exception for MusicBrainz API errors"""
    pass


class ServiceUnavailableError(MusicBrainzError):
    """Exception for 503 Service Unavailable errors"""
    pass


def extract_metadata_from_result(result: Dict[str, Any]) -> Dict[str, str]:
    """
    Extract key metadata from MusicBrainz result for database storage.
    """
    if not result:
        return {}

    release = result.get('release', {})
    full_release = result.get('full_release', {})

    # Extract artist name
    artist = "Unknown Artist"
    artist_credit = release.get('artist-credit')
    if artist_credit and isinstance(artist_credit, list):
        for credit in artist_credit:
            if isinstance(credit, dict) and 'artist' in credit:
                artist = credit['artist'].get('name', artist)
                break

    # Extract album title
    album = release.get('title', 'Unknown Album')

    # Extract first release date
    release_date = "Unknown"
    release_group = full_release.get('release-group')
    if release_group:
        release_date = release_group.get('first-release-date', 'Unknown')
    else:
        release_date = full_release.get('date', 'Unknown')

    # Extract MBID
    mbid = release.get('id', '')

    return {
        'artist': artist,
        'album': album,
        'release_date': release_date,
        'mbid': mbid
    }
