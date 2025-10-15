# Alternative Cover Art Management - Implementation Plan

## Context & Problem Statement

Currently, when an album's primary release has no cover art, the system uses a "smart fallback" strategy that:
1. Searches the release group for alternatives
2. Downloads up to 5 alternatives as `<barcode>-1.jpg`, `-2.jpg`, etc.
3. Auto-copies the first alternative as `<barcode>.jpg` (primary)

**Problem:** Users have no way to:
- See that alternatives exist
- Choose which alternative to use as primary
- Trigger alternative search for albums that already have a primary cover

**Solution:** Build UI in album detail pages to view, select, and search for alternative covers.

---

## Current System State

### Existing Code That Works
- `async_musicbrainz.py` - `RateLimitedMusicBrainz` class
  - `get_release_group_and_related_releases(mbid)` - Returns list of related release MBIDs
  - `download_cover_art(mbid, barcode, folder, try_related=True)` - Smart fallback download
  - Lines 336-343: Auto-copy first alternative as primary
- `app.py` - `/admin/queue/retry-coverart/<barcode>` endpoint
  - Returns `{success, message, covers: [{filename, url, size}], count}`
  - Already returns metadata about all downloaded covers

### File Naming Convention
- Primary: `<barcode>.jpg` (e.g., `5099700040022.jpg`)
- Alternatives: `<barcode>-N.jpg` (e.g., `5099700040022-1.jpg`, `-2.jpg`, etc.)

### Test Data
- **ELO "Out of the Blue"**: barcode `5099700040022`, MBID `6010a33e-03b4-4b97-ac69-5a2f8bd966c7`
  - Has 4 alternative covers: `-1.jpg` (524KB), `-2.jpg` (850KB), `-4.jpg` (87KB), `.jpg` (524KB primary)
- **Dido "Life for Rent"**: barcode `828765459822`, MBID `e89b748f-447e-44dc-9c8c-bcb2a5a5f1b6`
  - Has 5 alternative covers stored

---

## Requirements

### Must Have (Phase 1)
1. **View alternatives** - Show all cover variants for an album
2. **Select primary** - User can choose which variant becomes primary
3. **Visual feedback** - Thumbnails, file sizes, primary indicator

### Should Have (Phase 2)
4. **Search for alternatives** - Trigger smart fallback search for albums that only have primary
5. **Loading states** - Show progress during 20-30s search
6. **Success/error messages** - User feedback for all actions

### Nice to Have (Phase 3)
7. **React SPA integration** - Same functionality in React frontend
8. **Catalog indicators** - Badge showing "3 alternatives available"
9. **Batch operations** - Search alternatives for multiple albums

---

## Technical Design

### Backend APIs (3 new endpoints in app.py)

#### 1. GET /api/album/<barcode>/covers
**Purpose:** List all cover files for an album

**Implementation:**
```python
@app.route('/api/album/<barcode>/covers', methods=['GET'])
def get_album_covers(barcode):
    """Get list of all cover art files for an album"""
    try:
        import glob
        import os

        # Find all cover files for this barcode
        cover_pattern = os.path.join(COVERART_PATH, f"{barcode}*.jpg")
        cover_files = glob.glob(cover_pattern)

        if not cover_files:
            return jsonify({
                'success': True,
                'barcode': barcode,
                'covers': [],
                'count': 0
            })

        # Parse and structure the files
        covers = []
        for file_path in sorted(cover_files):
            filename = os.path.basename(file_path)
            size = os.path.getsize(file_path)

            # Determine if primary or variant
            is_primary = filename == f"{barcode}.jpg"
            variant = None
            if not is_primary:
                # Extract variant number from filename like "5099700040022-1.jpg"
                parts = filename.replace('.jpg', '').split('-')
                if len(parts) > 1:
                    try:
                        variant = int(parts[-1])
                    except ValueError:
                        pass

            covers.append({
                'filename': filename,
                'url': f'/static/coverart/{filename}',
                'size': size,
                'is_primary': is_primary,
                'variant': variant
            })

        # Sort: primary first, then by variant number
        covers.sort(key=lambda x: (not x['is_primary'], x['variant'] or 0))

        return jsonify({
            'success': True,
            'barcode': barcode,
            'covers': covers,
            'count': len(covers)
        })

    except Exception as e:
        print(f"Error getting covers for {barcode}: {e}")
        import traceback
        traceback.print_exc()
        return jsonify({'success': False, 'error': str(e)}), 500
```

**Response Example:**
```json
{
  "success": true,
  "barcode": "5099700040022",
  "covers": [
    {
      "filename": "5099700040022.jpg",
      "url": "/static/coverart/5099700040022.jpg",
      "size": 536889,
      "is_primary": true,
      "variant": null
    },
    {
      "filename": "5099700040022-1.jpg",
      "url": "/static/coverart/5099700040022-1.jpg",
      "size": 536889,
      "is_primary": false,
      "variant": 1
    },
    {
      "filename": "5099700040022-2.jpg",
      "url": "/static/coverart/5099700040022-2.jpg",
      "size": 871435,
      "is_primary": false,
      "variant": 2
    }
  ],
  "count": 3
}
```

#### 2. POST /api/album/<barcode>/set-primary-cover
**Purpose:** Set a specific cover variant as the primary

**Implementation:**
```python
@app.route('/api/album/<barcode>/set-primary-cover', methods=['POST'])
def set_primary_cover(barcode):
    """Set a specific cover variant as the primary cover"""
    try:
        import shutil
        import os

        data = request.get_json()
        source_filename = data.get('filename')

        if not source_filename:
            return jsonify({'success': False, 'error': 'filename parameter required'}), 400

        # Validate filename format
        if not source_filename.startswith(barcode) or not source_filename.endswith('.jpg'):
            return jsonify({'success': False, 'error': 'Invalid filename format'}), 400

        source_path = os.path.join(COVERART_PATH, source_filename)
        primary_path = os.path.join(COVERART_PATH, f"{barcode}.jpg")

        # Check source file exists
        if not os.path.exists(source_path):
            return jsonify({'success': False, 'error': 'Source file not found'}), 404

        # Copy (not move) to preserve the alternative
        shutil.copy2(source_path, primary_path)

        # Verify copy succeeded
        if not os.path.exists(primary_path):
            return jsonify({'success': False, 'error': 'Failed to copy file'}), 500

        return jsonify({
            'success': True,
            'message': f'Set {source_filename} as primary cover',
            'primary_url': f'/static/coverart/{barcode}.jpg?v={int(time.time())}',  # Cache bust
            'barcode': barcode
        })

    except Exception as e:
        print(f"Error setting primary cover for {barcode}: {e}")
        import traceback
        traceback.print_exc()
        return jsonify({'success': False, 'error': str(e)}), 500
```

**Request:**
```json
POST /api/album/5099700040022/set-primary-cover
{
  "filename": "5099700040022-2.jpg"
}
```

**Response:**
```json
{
  "success": true,
  "message": "Set 5099700040022-2.jpg as primary cover",
  "primary_url": "/static/coverart/5099700040022.jpg?v=1634567890",
  "barcode": "5099700040022"
}
```

#### 3. POST /api/album/<barcode>/search-alternatives
**Purpose:** Search for and download alternative covers from related releases

**Implementation:**
```python
@app.route('/api/album/<barcode>/search-alternatives', methods=['POST'])
def search_alternative_covers(barcode):
    """Search for alternative covers from related releases"""
    try:
        # Get album from catalog
        album = shared_data.get_catalog_item(barcode)
        if not album:
            return jsonify({'success': False, 'error': 'Album not found in catalog'}), 404

        mbid = album.get('MusicBrainz ID')
        if not mbid:
            return jsonify({'success': False, 'error': 'No MusicBrainz ID available'}), 400

        # Import MusicBrainz client
        from async_musicbrainz import RateLimitedMusicBrainz
        from rate_limiter import AdaptiveRateLimiter

        rate_limiter = AdaptiveRateLimiter()
        mb_client = RateLimitedMusicBrainz(rate_limiter)

        # Get count of existing covers before search
        import glob
        existing_files = glob.glob(os.path.join(COVERART_PATH, f"{barcode}*.jpg"))
        existing_count = len(existing_files)

        # Search for alternatives - but DON'T touch primary if it exists
        # We'll call download_cover_art with a modified approach:
        # Get related releases, then download only the alternatives

        try:
            related_info = mb_client.get_release_group_and_related_releases(mbid)
            related_releases = related_info.get('related_releases', [])

            if not related_releases:
                return jsonify({
                    'success': True,
                    'message': 'No related releases found',
                    'covers': [],
                    'count': existing_count,
                    'new_count': 0
                })

            # Download alternatives (skip if already exists)
            found_new = False
            for idx, related_mbid in enumerate(related_releases[:5]):
                # Start numbering from existing_count
                suffix = f"-{existing_count + idx}"
                dest_file = os.path.join(COVERART_PATH, f"{barcode}{suffix}.jpg")

                # Skip if already exists
                if os.path.exists(dest_file):
                    continue

                # Download this alternative
                if mb_client._download_cover_art_image(related_mbid, barcode, COVERART_PATH, suffix):
                    found_new = True

            # Get updated cover list
            all_files = glob.glob(os.path.join(COVERART_PATH, f"{barcode}*.jpg"))
            new_count = len(all_files)

            # Build response with all covers
            covers = []
            for file_path in sorted(all_files):
                filename = os.path.basename(file_path)
                size = os.path.getsize(file_path)
                is_primary = filename == f"{barcode}.jpg"
                covers.append({
                    'filename': filename,
                    'url': f'/static/coverart/{filename}',
                    'size': size,
                    'is_primary': is_primary
                })

            if found_new:
                return jsonify({
                    'success': True,
                    'message': f'Found {new_count - existing_count} new alternative cover(s)',
                    'covers': covers,
                    'count': new_count,
                    'new_count': new_count - existing_count
                })
            else:
                return jsonify({
                    'success': True,
                    'message': 'No new alternative covers found',
                    'covers': covers,
                    'count': new_count,
                    'new_count': 0
                })

        except Exception as e:
            print(f"Error searching alternatives: {e}")
            import traceback
            traceback.print_exc()
            return jsonify({
                'success': False,
                'error': f'Search failed: {str(e)}'
            }), 500

    except Exception as e:
        print(f"Error in search_alternative_covers for {barcode}: {e}")
        import traceback
        traceback.print_exc()
        return jsonify({'success': False, 'error': str(e)}), 500
```

**Response (Success):**
```json
{
  "success": true,
  "message": "Found 3 new alternative cover(s)",
  "covers": [...],
  "count": 4,
  "new_count": 3
}
```

**Response (Nothing Found):**
```json
{
  "success": true,
  "message": "No new alternative covers found",
  "covers": [...],
  "count": 1,
  "new_count": 0
}
```

---

### Frontend UI (templates/album_detail.html)

#### HTML Structure to Add

Insert after the existing album info section, before track listing:

```html
<!-- Alternative Covers Section -->
<div id="alternative-covers-section" style="margin: 2rem 0; padding: 1.5rem; background: #f8f9fa; border-radius: 8px;">
    <div style="display: flex; justify-content: space-between; align-items: center; margin-bottom: 1rem;">
        <h3 style="margin: 0;">
            Cover Art
            <span id="cover-count-badge" style="display: none; background: #007bff; color: white; padding: 0.25rem 0.5rem; border-radius: 12px; font-size: 0.8rem; margin-left: 0.5rem;"></span>
        </h3>
        <button
            id="search-alternatives-btn"
            onclick="searchAlternativeCovers()"
            style="padding: 0.5rem 1rem; background: #6f42c1; color: white; border: none; border-radius: 4px; cursor: pointer; font-size: 0.9rem;">
            <i class="fas fa-search"></i> Search for More Alternatives
        </button>
    </div>

    <div id="covers-loading" style="display: none; text-align: center; padding: 2rem;">
        <i class="fas fa-spinner fa-spin" style="font-size: 2rem; color: #007bff;"></i>
        <p style="margin-top: 1rem; color: #666;">Loading cover art...</p>
    </div>

    <div id="covers-gallery" style="display: none; gap: 1rem;">
        <!-- Populated by JavaScript -->
    </div>

    <div id="covers-message" style="display: none; padding: 1rem; text-align: center; color: #666;">
        <!-- Messages displayed here -->
    </div>
</div>

<!-- Cover Preview Modal -->
<div id="cover-preview-modal" style="display: none; position: fixed; top: 0; left: 0; right: 0; bottom: 0; background: rgba(0,0,0,0.8); z-index: 9999; padding: 2rem;" onclick="closePreview()">
    <div style="max-width: 800px; margin: 0 auto; background: white; border-radius: 8px; padding: 2rem;" onclick="event.stopPropagation()">
        <div style="display: flex; justify-content: space-between; align-items: center; margin-bottom: 1rem;">
            <h3 style="margin: 0;">Cover Preview</h3>
            <button onclick="closePreview()" style="background: none; border: none; font-size: 1.5rem; cursor: pointer;">&times;</button>
        </div>

        <div style="text-align: center; margin-bottom: 1.5rem;">
            <img id="preview-image" src="" style="max-width: 100%; max-height: 500px; border-radius: 4px;" />
        </div>

        <div id="preview-info" style="margin-bottom: 1rem; color: #666;">
            <!-- File info displayed here -->
        </div>

        <div style="display: flex; gap: 1rem; justify-content: center;">
            <button
                id="set-primary-btn"
                onclick="confirmSetPrimary()"
                style="padding: 0.75rem 1.5rem; background: #28a745; color: white; border: none; border-radius: 4px; cursor: pointer; font-size: 1rem;">
                <i class="fas fa-check"></i> Set as Primary Cover
            </button>
            <button
                onclick="closePreview()"
                style="padding: 0.75rem 1.5rem; background: #6c757d; color: white; border: none; border-radius: 4px; cursor: pointer; font-size: 1rem;">
                Cancel
            </button>
        </div>
    </div>
</div>
```

#### CSS Styles to Add

```html
<style>
.cover-thumbnail {
    position: relative;
    width: 150px;
    cursor: pointer;
    border: 3px solid transparent;
    border-radius: 8px;
    overflow: hidden;
    transition: all 0.2s ease;
}

.cover-thumbnail:hover {
    transform: translateY(-4px);
    box-shadow: 0 4px 12px rgba(0,0,0,0.2);
}

.cover-thumbnail.primary {
    border-color: #28a745;
}

.cover-thumbnail img {
    width: 100%;
    height: 150px;
    object-fit: cover;
    display: block;
}

.cover-thumbnail .cover-info {
    padding: 0.5rem;
    background: white;
    border-top: 1px solid #ddd;
}

.cover-thumbnail .cover-label {
    font-size: 0.75rem;
    font-weight: bold;
    color: #333;
    margin-bottom: 0.25rem;
}

.cover-thumbnail .cover-size {
    font-size: 0.7rem;
    color: #666;
}

.cover-thumbnail .primary-badge {
    position: absolute;
    top: 8px;
    right: 8px;
    background: #28a745;
    color: white;
    padding: 0.25rem 0.5rem;
    border-radius: 4px;
    font-size: 0.7rem;
    font-weight: bold;
}

#covers-gallery {
    display: grid;
    grid-template-columns: repeat(auto-fill, minmax(150px, 1fr));
    gap: 1rem;
}

.notification {
    position: fixed;
    top: 20px;
    right: 20px;
    padding: 1rem 1.5rem;
    border-radius: 4px;
    color: white;
    font-weight: 500;
    z-index: 10000;
    max-width: 400px;
    opacity: 0;
    transform: translateX(100%);
    transition: all 0.3s ease;
}

.notification.show {
    opacity: 1;
    transform: translateX(0);
}

.notification.success { background: #28a745; }
.notification.error { background: #dc3545; }
.notification.info { background: #007bff; }
</style>
```

#### JavaScript to Add

```html
<script>
const BARCODE = '{{ album.Barcode }}';
let currentCovers = [];
let selectedCover = null;

// Load covers on page load
document.addEventListener('DOMContentLoaded', function() {
    loadAlternativeCovers();
});

async function loadAlternativeCovers() {
    const gallery = document.getElementById('covers-gallery');
    const loading = document.getElementById('covers-loading');
    const message = document.getElementById('covers-message');
    const searchBtn = document.getElementById('search-alternatives-btn');

    loading.style.display = 'block';
    gallery.style.display = 'none';
    message.style.display = 'none';

    try {
        const response = await fetch(`/api/album/${BARCODE}/covers`);
        const data = await response.json();

        loading.style.display = 'none';

        if (data.success && data.count > 0) {
            currentCovers = data.covers;
            renderCoverGallery(data.covers);
            updateCoverBadge(data.count);

            // Hide search button if we already have alternatives
            if (data.count > 1) {
                searchBtn.style.display = 'none';
            }
        } else {
            // No covers found
            message.style.display = 'block';
            message.innerHTML = '<i class="fas fa-image"></i> No cover art available. Use the search button to find alternatives.';
        }

    } catch (error) {
        console.error('Error loading covers:', error);
        loading.style.display = 'none';
        message.style.display = 'block';
        message.innerHTML = '<i class="fas fa-exclamation-triangle"></i> Error loading cover art';
    }
}

function renderCoverGallery(covers) {
    const gallery = document.getElementById('covers-gallery');
    gallery.style.display = 'grid';
    gallery.innerHTML = '';

    covers.forEach(cover => {
        const thumbnail = document.createElement('div');
        thumbnail.className = 'cover-thumbnail' + (cover.is_primary ? ' primary' : '');
        thumbnail.onclick = () => previewCover(cover);

        const sizeKB = Math.round(cover.size / 1024);
        const label = cover.is_primary ? 'Primary' : `Variant ${cover.variant}`;

        thumbnail.innerHTML = `
            <img src="${cover.url}" alt="${label}" />
            ${cover.is_primary ? '<div class="primary-badge"><i class="fas fa-star"></i> Primary</div>' : ''}
            <div class="cover-info">
                <div class="cover-label">${label}</div>
                <div class="cover-size">${sizeKB} KB</div>
            </div>
        `;

        gallery.appendChild(thumbnail);
    });
}

function updateCoverBadge(count) {
    const badge = document.getElementById('cover-count-badge');
    if (count > 1) {
        badge.textContent = `${count} available`;
        badge.style.display = 'inline-block';
    } else {
        badge.style.display = 'none';
    }
}

function previewCover(cover) {
    selectedCover = cover;
    const modal = document.getElementById('cover-preview-modal');
    const image = document.getElementById('preview-image');
    const info = document.getElementById('preview-info');
    const setPrimaryBtn = document.getElementById('set-primary-btn');

    image.src = cover.url;

    const sizeKB = Math.round(cover.size / 1024);
    const label = cover.is_primary ? 'Primary Cover' : `Variant ${cover.variant}`;

    info.innerHTML = `
        <strong>${label}</strong><br>
        Filename: ${cover.filename}<br>
        Size: ${sizeKB} KB
    `;

    // Hide "Set as Primary" button if already primary
    if (cover.is_primary) {
        setPrimaryBtn.style.display = 'none';
    } else {
        setPrimaryBtn.style.display = 'inline-block';
    }

    modal.style.display = 'block';
}

function closePreview() {
    document.getElementById('cover-preview-modal').style.display = 'none';
    selectedCover = null;
}

async function confirmSetPrimary() {
    if (!selectedCover || selectedCover.is_primary) {
        return;
    }

    if (!confirm(`Set this cover as the primary cover art?\n\nThis will update what appears in the catalog.`)) {
        return;
    }

    const setPrimaryBtn = document.getElementById('set-primary-btn');
    setPrimaryBtn.disabled = true;
    setPrimaryBtn.innerHTML = '<i class="fas fa-spinner fa-spin"></i> Setting...';

    try {
        const response = await fetch(`/api/album/${BARCODE}/set-primary-cover`, {
            method: 'POST',
            headers: {
                'Content-Type': 'application/json'
            },
            body: JSON.stringify({
                filename: selectedCover.filename
            })
        });

        const data = await response.json();

        if (data.success) {
            showNotification('Primary cover updated successfully!', 'success');
            closePreview();

            // Reload covers to show updated primary
            setTimeout(() => {
                loadAlternativeCovers();

                // Update the main album cover image on the page
                const mainCoverImg = document.querySelector('img[src*="/static/coverart/"]');
                if (mainCoverImg) {
                    mainCoverImg.src = data.primary_url;
                }
            }, 500);
        } else {
            showNotification('Failed to update cover: ' + (data.error || 'Unknown error'), 'error');
            setPrimaryBtn.disabled = false;
            setPrimaryBtn.innerHTML = '<i class="fas fa-check"></i> Set as Primary Cover';
        }

    } catch (error) {
        console.error('Error setting primary:', error);
        showNotification('Error updating cover: ' + error.message, 'error');
        setPrimaryBtn.disabled = false;
        setPrimaryBtn.innerHTML = '<i class="fas fa-check"></i> Set as Primary Cover';
    }
}

async function searchAlternativeCovers() {
    const searchBtn = document.getElementById('search-alternatives-btn');
    const originalText = searchBtn.innerHTML;

    searchBtn.disabled = true;
    searchBtn.innerHTML = '<i class="fas fa-spinner fa-spin"></i> Searching (this may take 20-30 seconds)...';

    const message = document.getElementById('covers-message');
    message.style.display = 'block';
    message.innerHTML = '<i class="fas fa-spinner fa-spin"></i> Searching for alternative covers from related releases...';

    try {
        const response = await fetch(`/api/album/${BARCODE}/search-alternatives`, {
            method: 'POST'
        });

        const data = await response.json();

        if (data.success) {
            if (data.new_count > 0) {
                showNotification(`Found ${data.new_count} new alternative cover(s)!`, 'success');
                currentCovers = data.covers;
                renderCoverGallery(data.covers);
                updateCoverBadge(data.count);
                message.style.display = 'none';
                searchBtn.style.display = 'none'; // Hide after successful search
            } else {
                showNotification('No new alternative covers found', 'info');
                message.innerHTML = '<i class="fas fa-info-circle"></i> No additional alternative covers were found for this album.';
                searchBtn.disabled = false;
                searchBtn.innerHTML = originalText;
            }
        } else {
            showNotification('Search failed: ' + (data.error || 'Unknown error'), 'error');
            message.innerHTML = '<i class="fas fa-times-circle"></i> Search failed. Please try again later.';
            searchBtn.disabled = false;
            searchBtn.innerHTML = originalText;
        }

    } catch (error) {
        console.error('Error searching alternatives:', error);
        showNotification('Error searching for alternatives: ' + error.message, 'error');
        message.innerHTML = '<i class="fas fa-times-circle"></i> Error occurred during search.';
        searchBtn.disabled = false;
        searchBtn.innerHTML = originalText;
    }
}

function showNotification(message, type) {
    const notification = document.createElement('div');
    notification.className = `notification ${type}`;

    const icon = type === 'success' ? 'check-circle' :
                 type === 'error' ? 'times-circle' : 'info-circle';

    notification.innerHTML = `<i class="fas fa-${icon}"></i> ${message}`;

    document.body.appendChild(notification);

    // Animate in
    setTimeout(() => {
        notification.classList.add('show');
    }, 100);

    // Animate out and remove
    setTimeout(() => {
        notification.classList.remove('show');
        setTimeout(() => {
            if (notification.parentNode) {
                notification.parentNode.removeChild(notification);
            }
        }, 300);
    }, 4000);
}
</script>
```

---

## Implementation Sequence

### Step 1: Backend APIs
1. Add `get_album_covers()` endpoint to `app.py`
2. Add `set_primary_cover()` endpoint to `app.py`
3. Test both endpoints with curl/Postman
4. Add `search_alternative_covers()` endpoint to `app.py`
5. Test search endpoint with test album

### Step 2: Frontend UI
1. Add HTML structure to `templates/album_detail.html`
2. Add CSS styles
3. Add JavaScript functions
4. Test with album that has alternatives (ELO)
5. Test with album that has no alternatives

### Step 3: Testing
1. Test viewing alternatives
2. Test selecting primary
3. Test searching for alternatives
4. Test error cases (no MBID, network errors)
5. Test on mobile/responsive

### Step 4: Polish (Optional)
1. Add to React SPA if desired
2. Add catalog view indicators
3. Batch search tool

---

## Key Implementation Notes

### Rate Limiting
- Search uses existing `AdaptiveRateLimiter`
- Each related release download properly rate-limited
- Sequential downloads to avoid 503 errors

### File Operations
- Use `shutil.copy2()` to preserve alternatives
- Never delete variant files
- Cache-bust primary URL with `?v=timestamp`

### Error Handling
- All API calls wrapped in try/catch
- User-friendly error messages
- Graceful degradation if features unavailable

### Security
- Validate barcode format in all endpoints
- Check filename doesn't escape COVERART_PATH
- Sanitize all user inputs

---

## Testing Checklist

### Backend API Tests
- [ ] GET /api/album/<barcode>/covers returns correct structure
- [ ] GET /api/album/<barcode>/covers handles album with no covers
- [ ] POST /api/album/<barcode>/set-primary-cover updates primary
- [ ] POST /api/album/<barcode>/set-primary-cover validates filename
- [ ] POST /api/album/<barcode>/search-alternatives finds new covers
- [ ] POST /api/album/<barcode>/search-alternatives handles no results
- [ ] All endpoints handle invalid barcode gracefully

### Frontend UI Tests
- [ ] Cover gallery displays on page load
- [ ] Clicking thumbnail opens preview modal
- [ ] "Set as Primary" button works correctly
- [ ] Modal closes on cancel/background click
- [ ] Search button triggers search
- [ ] Loading states show during operations
- [ ] Success/error notifications appear
- [ ] Page updates after setting primary

### Edge Cases
- [ ] Album with only primary cover
- [ ] Album with no covers at all
- [ ] Album with 10+ alternatives
- [ ] Very large cover files (>10MB)
- [ ] Search returns no new results
- [ ] Network error during search
- [ ] Concurrent requests handling

---

## Files Modified

1. **app.py** (~200 lines added)
   - 3 new API endpoints
   - Helper functions for file operations

2. **templates/album_detail.html** (~400 lines added)
   - HTML structure for gallery
   - CSS styles
   - JavaScript functions

3. **ALTERNATIVE_COVERS_PLAN.md** (this file)
   - Complete implementation plan

---

## Future Enhancements

### Phase 3 Features
1. **React SPA Integration**
   - Add cover gallery to React album view
   - Use React hooks for state management
   - Smooth animations/transitions

2. **Catalog View Indicators**
   - Badge showing "3 alternatives"
   - Hover preview of alternatives
   - Quick select from catalog

3. **Batch Operations**
   - Search alternatives for all albums missing covers
   - Bulk download with progress bar
   - Queue management

4. **Advanced Features**
   - Image comparison slider
   - Automatic duplicate detection (by hash)
   - Image quality scoring
   - Community voting on best cover

---

## Estimated Time

- **Backend APIs**: 2 hours
- **Frontend UI**: 3 hours
- **Testing & Polish**: 1 hour
- **Total**: 6 hours

---

## Success Criteria

✓ Users can view all cover alternatives for an album
✓ Users can select which cover to use as primary
✓ Users can search for new alternatives on-demand
✓ All operations properly rate-limited
✓ Clear visual feedback for all actions
✓ Works on desktop and mobile
✓ No breaking changes to existing functionality

---

## Notes for Future Implementation

- This plan assumes Flask app structure from `app.py`
- Barcode variable in template: `{{ album.Barcode }}`
- Cover art path: `COVERART_PATH` environment variable
- Shared data access: `shared_data.get_catalog_item(barcode)`
- Existing endpoint pattern: `/api/album/<barcode>/...`

Test with:
- ELO "Out of the Blue" - barcode `5099700040022` (has 4 covers)
- Dido "Life for Rent" - barcode `828765459822` (has 5 covers)
