import musicbrainzngs
import requests
import os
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
    
    def download_cover_art(self, mbid: str, barcode: str, folder: str = "coverart") -> bool:
        """
        Download cover art for a release MBID using MusicBrainz library.
        Returns True if successful, False if no cover art available.
        """
        import traceback
        import sys
        import time
        from datetime import datetime
        
        timestamp = datetime.now().strftime("%H:%M:%S")
        print(f"[COVER ART {timestamp}] Starting download for barcode={barcode}, mbid={mbid}")
        print(f"[COVER ART DEBUG] Working directory: {os.getcwd()}")
        print(f"[COVER ART DEBUG] Target folder: {folder} -> {os.path.abspath(folder)}")
        print(f"[COVER ART DEBUG] Python/OS: {sys.platform} {sys.version.split()[0]}")
        print(f"[COVER ART DEBUG] Using MusicBrainz library instead of direct HTTP")
        
        try:
            os.makedirs(folder, exist_ok=True)
            print(f"[COVER ART] Folder ensured: {folder}")
            print(f"[COVER ART DEBUG] Folder permissions: {oct(os.stat(folder).st_mode)[-3:]}")
            print(f"[COVER ART DEBUG] Disk space check: {self._check_disk_space(folder)}")
        except Exception as e:
            print(f"[COVER ART ERROR] [PERMANENT] Failed to create folder {folder}: {e}")
            print(f"[COVER ART DEBUG] Error type: {type(e).__name__}")
            traceback.print_exc()
            return False
        
        dest_path = os.path.join(folder, f"{barcode}.jpg")
        print(f"[COVER ART] Destination path: {dest_path}")
        
        # Check if file already exists
        if os.path.exists(dest_path):
            file_size = os.path.getsize(dest_path)
            print(f"[COVER ART] File already exists: {dest_path} (size: {file_size} bytes)")
            if file_size > 0:
                print(f"[COVER ART] Existing file is valid, skipping download")
                return True
            else:
                print(f"[COVER ART] Existing file is empty, will re-download")
        
        # Retry logic with exponential backoff for all non-permanent errors
        max_retries = 3
        for attempt in range(max_retries + 1):
            try:
                print(f"[COVER ART] Attempt {attempt + 1}/{max_retries + 1}: Calling musicbrainzngs.get_image_front('{mbid}')")
                
                # Apply our rate limiter before MusicBrainz call
                self.rate_limiter.wait_if_needed()
                print(f"[COVER ART] Rate limiter passed (delay: {self.rate_limiter.get_current_delay():.1f}s)")
                
                # Use musicbrainzngs library for download
                image_data = musicbrainzngs.get_image_front(mbid)
                
                # Report success to rate limiter
                self.rate_limiter.on_request_success()
                
                print(f"[COVER ART] MusicBrainz library returned data: {len(image_data)} bytes")
                print(f"[COVER ART DEBUG] Image data type: {type(image_data)}")
                
                if not image_data:
                    print(f"[COVER ART ERROR] No image data returned from MusicBrainz")
                    return False
                
                # Success - break out of retry loop
                break
                
            except musicbrainzngs.ResponseError as e:
                if e.cause.code == 404:
                    print(f"[COVER ART] [PERMANENT] No cover art available for MBID {mbid} (404 Not Found)")
                    self._log_permanent_failure(barcode, mbid, f"404 - No cover art available")
                    return False
                else:
                    # All other HTTP errors are treated as temporary and use backoff
                    print(f"[COVER ART ERROR] [TEMPORARY] HTTP {e.cause.code} error on attempt {attempt + 1}: {e}")
                    self.rate_limiter.on_503_error()  # Use backoff for all errors
                    
                    if attempt >= max_retries:
                        print(f"[COVER ART ERROR] Max retries exceeded for MBID {mbid} (HTTP {e.cause.code})")
                        return False
                    else:
                        retry_delay = 2 ** attempt  # Exponential backoff: 1s, 2s, 4s
                        print(f"[COVER ART] Retrying in {retry_delay}s...")
                        time.sleep(retry_delay)
                        continue
            except Exception as e:
                # All other exceptions are treated as temporary and use backoff
                print(f"[COVER ART ERROR] [TEMPORARY] Unexpected error on attempt {attempt + 1}: {e}")
                self.rate_limiter.on_503_error()  # Use backoff for all errors
                
                if attempt >= max_retries:
                    print(f"[COVER ART ERROR] Max retries exceeded for MBID {mbid}")
                    traceback.print_exc()
                    return False
                else:
                    retry_delay = 2 ** attempt
                    print(f"[COVER ART] Retrying in {retry_delay}s after unexpected error...")
                    time.sleep(retry_delay)
                    continue
            
            try:
                with open(dest_path, "wb") as f:
                    f.write(image_data)
                print(f"[COVER ART] File written to {dest_path}")
                
                # Verify file was written correctly
                if os.path.exists(dest_path):
                    actual_size = os.path.getsize(dest_path)
                    print(f"[COVER ART] File verification: exists={os.path.exists(dest_path)}, size={actual_size}")
                    if actual_size > 0:
                        print(f"[COVER ART SUCCESS] Downloaded cover art to {dest_path} ({actual_size} bytes)")
                        return True
                    else:
                        print(f"[COVER ART ERROR] File was created but is empty: {dest_path}")
                        return False
                else:
                    print(f"[COVER ART ERROR] File does not exist after write attempt: {dest_path}")
                    return False
                    
            except IOError as e:
                print(f"[COVER ART ERROR] [PERMANENT] File write failed for {dest_path}: {e}")
                print(f"[COVER ART DEBUG] Error type: {type(e).__name__}")
                traceback.print_exc()
                return False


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