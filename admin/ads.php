<?php
require __DIR__ . '/includes/auth.php';
require_login();

function clean_url($u)
{
    $u = trim((string)$u);
    if ($u === '') return '';
    if (mb_strlen($u) > 500 || !preg_match('#^https?://[^\s]+$#i', $u) || !filter_var($u, FILTER_VALIDATE_URL)) return null;
    return $u;
}

function save_ad_image($f)
{
    if (!$f || !isset($f['error']) || $f['error'] === UPLOAD_ERR_NO_FILE) return ['', null];
    if ($f['error'] !== UPLOAD_ERR_OK) return ['', 'Image upload failed (code ' . $f['error'] . ').'];
    if ($f['size'] > 2 * 1024 * 1024) return ['', 'Image too large. Max 2 MB.'];
    $info = @getimagesize($f['tmp_name']);
    if (!in_array(isset($info[2]) ? $info[2] : 0, [IMAGETYPE_JPEG, IMAGETYPE_PNG, IMAGETYPE_WEBP], true)) {
        return ['', 'Image must be JPG, PNG or WEBP.'];
    }
    if (!defined('IMGBB_API_KEY') || IMGBB_API_KEY === '') return ['', 'IMGBB_API_KEY not set in config.php.'];

    $ch = curl_init('https://api.imgbb.com/1/upload?key=' . rawurlencode(IMGBB_API_KEY));
    curl_setopt_array($ch, [
        CURLOPT_POST           => true,
        CURLOPT_POSTFIELDS     => ['image' => base64_encode((string)file_get_contents($f['tmp_name']))],
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_CONNECTTIMEOUT => 10,
        CURLOPT_TIMEOUT        => 60,
    ]);
    $out     = curl_exec($ch);
    $curlErr = $out === false ? curl_error($ch) : '';
    $status  = (int)curl_getinfo($ch, CURLINFO_HTTP_CODE);
    curl_close($ch);

    if ($out === false) return ['', 'imgbb network error: ' . $curlErr];
    $j   = json_decode((string)$out, true);
    $url = (is_array($j) && isset($j['data']['url'])) ? $j['data']['url'] : '';
    if ($status !== 200 || !is_string($url) || strpos($url, 'https://') !== 0) {
        $msg = (is_array($j) && isset($j['error']['message'])) ? $j['error']['message'] : '';
        return ['', 'imgbb upload failed' . ($msg !== '' ? ': ' . $msg : ' (HTTP ' . $status . ')') . '.'];
    }
    return [$url, null];
}

// ─────────────────────────── POST Handlers ───────────────────────────
if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    csrf_check();
    $act = trim(isset($_POST['_action']) ? $_POST['_action'] : '');

    // ── Save or Update Active Ad ──
    if ($act === 'save') {
        $title       = trim(isset($_POST['title']) ? $_POST['title'] : '');
        $description = trim(isset($_POST['description']) ? $_POST['description'] : '');
        $rawUrl      = trim(isset($_POST['redirect_url']) ? $_POST['redirect_url'] : '');
        $existingImg = trim(isset($_POST['existing_image_url']) ? $_POST['existing_image_url'] : '');
        $customImg   = trim(isset($_POST['custom_image_url']) ? $_POST['custom_image_url'] : '');
        $enabled     = !empty($_POST['enabled']);
        $skipSeconds = isset($_POST['skip_seconds']) ? (int)$_POST['skip_seconds'] : 5;
        if ($skipSeconds < 0) $skipSeconds = 0;
        if ($skipSeconds > 60) $skipSeconds = 60;

        if ($title === '') {
            flash('danger', 'Ad Title is required.');
            header('Location: ads.php'); exit;
        }

        $urlClean = '';
        if ($rawUrl !== '') {
            $urlClean = clean_url($rawUrl);
            if ($urlClean === null) {
                flash('danger', 'Invalid Redirection URL. Must start with http:// or https://');
                header('Location: ads.php'); exit;
            }
        }

        // Image handling: 1) uploaded file -> 2) custom image url -> 3) existing image
        $finalImgUrl = $existingImg;
        if ($customImg !== '') {
            $cleanCustom = clean_url($customImg);
            if ($cleanCustom === null) {
                flash('danger', 'Invalid Custom Image URL.');
                header('Location: ads.php'); exit;
            }
            $finalImgUrl = $cleanCustom;
        }

        if (isset($_FILES['image']) && ($_FILES['image']['error'] ?? UPLOAD_ERR_NO_FILE) !== UPLOAD_ERR_NO_FILE) {
            $uploadRes = save_ad_image($_FILES['image']);
            if ($uploadRes[1] !== null) {
                flash('danger', $uploadRes[1]);
                header('Location: ads.php'); exit;
            }
            if ($uploadRes[0] !== '') {
                $finalImgUrl = $uploadRes[0];
            }
        }

        $now = (int)(microtime(true) * 1000);
        $adData = [
            'title'        => $title,
            'description'  => $description,
            'imageUrl'     => $finalImgUrl,
            'redirectUrl'  => $urlClean,
            'skipSeconds'  => $skipSeconds,
            'enabled'      => $enabled,
            'updatedAt'    => $now,
        ];

        try {
            // Update active popup ad node
            fb()->setDoc('popup_ad', $adData);

            // Also keep an entry in ads history
            $historyEntry = $adData;
            $historyEntry['createdAt'] = $now;
            fb()->createDoc('ads', $historyEntry);

            flash('success', $enabled ? 'Ad saved and activated! It will now show on app opening.' : 'Ad saved (currently disabled).');
        } catch (Exception $e) {
            flash('danger', 'Database error: ' . $e->getMessage());
        }
        header('Location: ads.php'); exit;
    }

    // ── Toggle Active Status ──
    if ($act === 'toggle') {
        try {
            $current = fb()->getDoc('popup_ad') ?? [];
            $newStatus = empty($current['enabled']);
            fb()->setDoc('popup_ad', ['enabled' => $newStatus, 'updatedAt' => (int)(microtime(true) * 1000)]);
            flash('success', $newStatus ? 'Popup Ad enabled! Will display on app opening.' : 'Popup Ad disabled.');
        } catch (Exception $e) {
            flash('danger', 'Error updating status: ' . $e->getMessage());
        }
        header('Location: ads.php'); exit;
    }

    // ── Delete / Disable Active Ad ──
    if ($act === 'delete_active') {
        try {
            fb()->setDoc('popup_ad', [
                'enabled'     => false,
                'title'       => '',
                'description' => '',
                'imageUrl'    => '',
                'redirectUrl' => '',
                'updatedAt'   => (int)(microtime(true) * 1000),
            ]);
            flash('success', 'Active ad cleared and disabled.');
        } catch (Exception $e) {
            flash('danger', 'Error clearing ad: ' . $e->getMessage());
        }
        header('Location: ads.php'); exit;
    }

    // ── Activate from History ──
    if ($act === 'activate_history') {
        $historyId = trim(isset($_POST['id']) ? $_POST['id'] : '');
        if ($historyId !== '') {
            try {
                $doc = fb()->getDoc('ads/' . $historyId);
                if (is_array($doc)) {
                    $doc['enabled']   = true;
                    $doc['updatedAt'] = (int)(microtime(true) * 1000);
                    unset($doc['id']);
                    fb()->setDoc('popup_ad', $doc);
                    flash('success', 'Selected ad is now active in the app!');
                }
            } catch (Exception $e) {
                flash('danger', 'Error activating ad: ' . $e->getMessage());
            }
        }
        header('Location: ads.php'); exit;
    }

    // ── Delete from History ──
    if ($act === 'delete_history') {
        $historyId = trim(isset($_POST['id']) ? $_POST['id'] : '');
        if ($historyId !== '') {
            try {
                fb()->deleteDoc('ads/' . rawurlencode($historyId));
                flash('success', 'History item deleted.');
            } catch (Exception $e) {
                flash('danger', 'Error deleting item: ' . $e->getMessage());
            }
        }
        header('Location: ads.php'); exit;
    }

    header('Location: ads.php'); exit;
}

// ─────────────────────────── Load Active Ad & History ───────────────────
$activeAd = [];
try {
    $activeAd = fb()->getDoc('popup_ad') ?? [];
} catch (Exception $e) {}

$isAdEnabled = !empty($activeAd['enabled']);
$adTitle     = (string)(isset($activeAd['title']) ? $activeAd['title'] : '');
$adDesc      = (string)(isset($activeAd['description']) ? $activeAd['description'] : '');
$adImg       = (string)(isset($activeAd['imageUrl']) ? $activeAd['imageUrl'] : '');
$adUrl       = (string)(isset($activeAd['redirectUrl']) ? $activeAd['redirectUrl'] : '');
$adSkip      = isset($activeAd['skipSeconds']) ? (int)$activeAd['skipSeconds'] : 5;
$adUpdatedAt = isset($activeAd['updatedAt']) ? fmt_date((int)($activeAd['updatedAt'] / 1000)) : '—';

// Load recent ads history
$historyAds = [];
try {
    $rawHistory = fb()->getRaw('ads');
    if (is_array($rawHistory)) {
        foreach ($rawHistory as $k => $v) {
            if (!is_array($v)) continue;
            $v['id'] = (string)$k;
            $historyAds[] = $v;
        }
        usort($historyAds, function($a, $b) {
            return (isset($b['updatedAt']) ? (int)$b['updatedAt'] : 0) - (isset($a['updatedAt']) ? (int)$a['updatedAt'] : 0);
        });
    }
} catch (Exception $e) {}

$flashes = flash_pull();

$pageTitle = 'Manage Ads';
$active    = 'ads';
require __DIR__ . '/includes/header.php';
?>

<!-- flash messages via snackbar -->
<?php foreach ($flashes as $fl): ?>
<script>document.addEventListener('DOMContentLoaded', function(){ snack(<?= json_encode($fl['type'], JSON_HEX_TAG) ?>, <?= json_encode($fl['msg'], JSON_HEX_TAG|JSON_HEX_QUOT|JSON_HEX_APOS|JSON_HEX_AMP) ?>); });</script>
<?php endforeach; ?>

<div class="page-head d-flex flex-wrap align-items-center justify-content-between gap-3 mb-4">
  <div>
    <h1>Manage Ads
      <?php if ($isAdEnabled && ($adTitle !== '' || $adImg !== '')): ?>
        <span class="badge-soft ok align-middle ms-2"><i class="bi bi-broadcast me-1"></i>Live in App</span>
      <?php else: ?>
        <span class="badge-soft bad align-middle ms-2"><i class="bi bi-pause-circle me-1"></i>Disabled</span>
      <?php endif; ?>
    </h1>
    <p>Ad will be displayed when users open the app. Close (cut) button appears automatically after 10 seconds.</p>
  </div>
  <div class="d-flex align-items-center gap-2">
    <?php if ($adTitle !== '' || $adImg !== ''): ?>
    <form method="post" class="d-inline">
      <?= csrf_field() ?>
      <input type="hidden" name="_action" value="toggle">
      <button type="submit" class="btn <?= $isAdEnabled ? 'btn-soft' : 'btn-brand' ?>">
        <i class="bi <?= $isAdEnabled ? 'bi-pause-fill' : 'bi-play-fill' ?> me-1"></i>
        <?= $isAdEnabled ? 'Pause Ad' : 'Enable Ad Now' ?>
      </button>
    </form>
    <?php endif; ?>
  </div>
</div>

<div class="row g-4">
  <!-- ══════════════ LEFT: AD CONFIGURATION FORM ══════════════ -->
  <div class="col-lg-7">
    <div class="card shadow-sm h-100">
      <div class="card-header d-flex align-items-center justify-content-between">
        <div class="d-flex align-items-center gap-2">
          <div class="stat-icon" style="width:36px;height:36px;font-size:1.1rem">
            <i class="bi bi-badge-ad"></i>
          </div>
          <span>Active Ad Setup</span>
        </div>
        <small class="text-muted">Last updated: <?= e($adUpdatedAt) ?></small>
      </div>

      <div class="card-body p-4">
        <form method="post" enctype="multipart/form-data" data-progress id="adForm">
          <?= csrf_field() ?>
          <input type="hidden" name="_action" value="save">
          <input type="hidden" name="existing_image_url" id="existingImageUrl" value="<?= e($adImg) ?>">

          <!-- Enable Switch Banner -->
          <div class="rounded-3 p-3 mb-4 d-flex align-items-center justify-content-between"
               style="background:<?= $isAdEnabled ? '#f1fdf5' : '#f8fafc' ?>;border:1px solid <?= $isAdEnabled ? '#bbf7d0' : '#e2e8f0' ?>;">
            <div>
              <div class="fw-bold" style="color:<?= $isAdEnabled ? '#166534' : 'var(--ink)' ?>">
                <i class="bi <?= $isAdEnabled ? 'bi-check-circle-fill text-success' : 'bi-dash-circle text-muted' ?> me-1"></i>
                Display Ad on App Launch
              </div>
              <small class="text-muted">When enabled, anyone opening the app will see this ad (close button after the skip time below).</small>
            </div>
            <div class="form-check form-switch fs-4 mb-0">
              <input class="form-check-input" type="checkbox" name="enabled" id="adEnabledSwitch" value="1" <?= ($isAdEnabled || empty($activeAd)) ? 'checked' : '' ?>>
            </div>
          </div>

          <!-- Title -->
          <div class="mb-3">
            <label class="form-label">Ad Title <span class="text-danger">*</span></label>
            <input type="text" name="title" id="inputTitle" class="form-control form-control-lg"
                   placeholder="e.g. Special Holiday Offer &bull; 50% Off!"
                   value="<?= e($adTitle) ?>" maxlength="150" required>
            <div class="form-text">Displayed prominently at the top of the ad dialog.</div>
          </div>

          <!-- Description -->
          <div class="mb-3">
            <label class="form-label">Ad Description</label>
            <textarea name="description" id="inputDesc" class="form-control" rows="3"
                      placeholder="e.g. Scan your business cards seamlessly with Scan2Chat Pro. Tap below to learn more!"><?= e($adDesc) ?></textarea>
            <div class="form-text">Brief message or call to action.</div>
          </div>

          <!-- Redirection URL -->
          <div class="mb-3">
            <label class="form-label">Redirection URL <small class="text-muted">(where user lands when tapping ad)</small></label>
            <div class="input-icon">
              <i class="bi bi-box-arrow-up-right"></i>
              <input type="url" name="redirect_url" id="inputUrl" class="form-control"
                     placeholder="https://example.com/promo or https://wa.me/..."
                     value="<?= e($adUrl) ?>">
            </div>
            <div class="form-text">Optional link. Tapping the ad image or action button in the app opens this URL.</div>
          </div>

          <!-- Skip Time -->
          <div class="mb-3">
            <label class="form-label">Time to Skip <small class="text-muted">(seconds before close button appears)</small></label>
            <div class="input-icon">
              <i class="bi bi-hourglass-split"></i>
              <input type="number" name="skip_seconds" id="inputSkip" class="form-control"
                     min="0" max="60" step="1" value="<?= (int)$adSkip ?>">
            </div>
            <div class="form-text">e.g. 2, 3, 10. Use 0 to show the close button immediately. Max 60.</div>
          </div>

          <!-- Image Selection (Upload or URL) -->
          <div class="mb-4">
            <label class="form-label">Ad Image <small class="text-muted">(JPG, PNG, WEBP &le; 2 MB)</small></label>
            <div class="row g-2 align-items-center mb-2">
              <div class="col-sm-7">
                <input type="file" name="image" id="inputImageFile" class="form-control" accept="image/jpeg,image/png,image/webp">
              </div>
              <div class="col-sm-5 text-sm-end text-muted small">
                Auto-hosted via imgbb
              </div>
            </div>

            <!-- Alternative Custom URL -->
            <div class="input-icon mt-2">
              <i class="bi bi-link-45deg"></i>
              <input type="url" name="custom_image_url" id="inputCustomImg" class="form-control"
                     placeholder="Or paste an image URL directly (https://...)"
                     value="">
            </div>

            <?php if ($adImg !== ''): ?>
            <div class="mt-2 d-flex align-items-center gap-3 p-2 border rounded-3 bg-light">
              <img src="<?= e($adImg) ?>" alt="Ad preview" style="width:54px;height:54px;object-fit:cover;border-radius:8px">
              <div class="flex-grow-1 min-w-0">
                <small class="fw-semibold d-block text-truncate">Current Image</small>
                <a href="<?= e($adImg) ?>" target="_blank" class="small text-muted text-truncate d-block"><?= e($adImg) ?></a>
              </div>
              <button type="button" class="btn btn-sm btn-outline-danger" id="btnRemoveImage" title="Remove current image">
                <i class="bi bi-x-lg"></i>
              </button>
            </div>
            <?php endif; ?>
          </div>

          <!-- Action buttons -->
          <div class="d-flex align-items-center justify-content-between pt-2 border-top">
            <button type="submit" class="btn btn-brand px-4 py-2">
              <i class="bi bi-check2-circle me-1"></i>Save &amp; Apply Ad
            </button>

            <?php if ($adTitle !== '' || $adImg !== ''): ?>
            <button type="button" class="btn btn-outline-danger btn-sm"
                    data-confirm="Clear and completely disable this ad?"
                    data-confirm-title="Clear Active Ad"
                    data-confirm-ok="Clear Ad"
                    onclick="document.getElementById('clearAdForm').submit();">
              <i class="bi bi-trash3 me-1"></i>Clear Ad
            </button>
            <?php endif; ?>
          </div>
        </form>

        <!-- Hidden form for clearing active ad -->
        <form method="post" id="clearAdForm" style="display:none">
          <?= csrf_field() ?>
          <input type="hidden" name="_action" value="delete_active">
        </form>
      </div>
    </div>
  </div>

  <!-- ══════════════ RIGHT: LIVE PHONE PREVIEW ══════════════ -->
  <div class="col-lg-5">
    <div class="card shadow-sm h-100">
      <div class="card-header d-flex align-items-center justify-content-between">
        <div class="d-flex align-items-center gap-2">
          <i class="bi bi-phone text-muted fs-5"></i>
          <span>App Launch Ad Preview</span>
        </div>
        <button type="button" class="btn btn-sm btn-soft" id="btnSimulate">
          <i class="bi bi-arrow-repeat me-1"></i>Simulate 10s Timer
        </button>
      </div>

      <div class="card-body p-4 d-flex flex-column align-items-center justify-content-center" style="background:#f8fafc">
        <!-- Phone Frame Container -->
        <div style="width:100%;max-width:320px;border-radius:32px;background:#0f172a;padding:12px;box-shadow:0 20px 40px rgba(15,23,42,.2)">
          <!-- Phone Speaker Notch -->
          <div class="d-flex justify-content-center mb-2">
            <div style="width:48px;height:4px;background:#334155;border-radius:4px"></div>
          </div>

          <!-- App Screen -->
          <div style="background:#1e293b;border-radius:24px;overflow:hidden;position:relative;min-height:510px;display:flex;align-items:center;justify-content:center;padding:16px;">
            <!-- Background Simulated App UI (Blurred) -->
            <div style="position:absolute;inset:0;opacity:0.25;padding:16px;pointer-events:none;background:radial-gradient(circle at top, #25D366 0%, transparent 70%)">
              <div style="height:24px;width:60%;background:#fff;border-radius:6px;margin-bottom:12px"></div>
              <div style="height:80px;background:#fff;border-radius:12px;margin-bottom:10px"></div>
              <div style="height:80px;background:#fff;border-radius:12px;margin-bottom:10px"></div>
              <div style="height:80px;background:#fff;border-radius:12px;"></div>
            </div>

            <!-- Ad Popup Card inside Phone -->
            <div id="previewCard" style="position:relative;z-index:2;width:100%;background:#ffffff;border-radius:20px;overflow:hidden;box-shadow:0 15px 35px rgba(0,0,0,.4);animation:popIn .3s ease">
              <!-- Header Bar with Timer / Cut Button -->
              <div style="position:absolute;top:10px;right:10px;z-index:10;">
                <!-- Countdown Pill -->
                <div id="previewTimerPill" style="background:rgba(0,0,0,.65);color:#fff;font-size:11px;font-weight:600;padding:4px 8px;border-radius:999px;backdrop-filter:blur(4px);display:flex;align-items:center;gap:4px">
                  <i class="bi bi-clock"></i>
                  <span>Close in <b id="previewSeconds">10</b>s</span>
                </div>
                <!-- Cut / Close Button (hidden initially, shown after 10s) -->
                <button type="button" id="previewCloseBtn" style="display:none;width:30px;height:30px;border-radius:50%;background:#0f172a;color:#fff;border:2px solid #ffffff;font-size:14px;display:none;place-items:center;box-shadow:0 4px 10px rgba(0,0,0,.3);cursor:pointer">
                  &times;
                </button>
              </div>

              <!-- Ad Image -->
              <div id="previewImageWrapper" style="width:100%;height:180px;background:#e2e8f0;display:flex;align-items:center;justify-content:center;overflow:hidden">
                <img id="previewImg" src="<?= e($adImg) ?>" alt="" style="width:100%;height:100%;object-fit:cover;display:<?= $adImg !== '' ? 'block' : 'none' ?>;">
                <div id="previewImgPlaceholder" style="display:<?= $adImg === '' ? 'flex' : 'none' ?>;flex-direction:column;align-items:center;color:#94a3b8">
                  <i class="bi bi-image fs-1 mb-1"></i>
                  <span style="font-size:12px">Ad Image Banner</span>
                </div>
              </div>

              <!-- Ad Details -->
              <div style="padding:16px;">
                <h5 id="previewTitle" style="font-size:15px;font-weight:700;color:#0f172a;margin-bottom:6px;line-height:1.3">
                  <?= e($adTitle !== '' ? $adTitle : 'Your Ad Title Here') ?>
                </h5>
                <p id="previewDesc" style="font-size:12px;color:#64748b;margin-bottom:14px;line-height:1.4">
                  <?= e($adDesc !== '' ? $adDesc : 'Your promotional description will be displayed here for users opening the app.') ?>
                </p>

                <!-- Action Button -->
                <div style="display:flex;align-items:center;justify-content:space-between;gap:8px">
                  <button type="button" class="btn btn-brand btn-sm w-100" style="font-size:13px;padding:8px 12px;border-radius:10px">
                    <span id="previewActionText">Learn More</span>
                    <i class="bi bi-arrow-right ms-1"></i>
                  </button>
                </div>
              </div>
            </div>
          </div>

          <!-- Phone Home Indicator Bar -->
          <div class="d-flex justify-content-center mt-2">
            <div style="width:90px;height:4px;background:#475569;border-radius:4px"></div>
          </div>
        </div>

        <small class="text-muted mt-3 text-center" style="font-size:12px">
          <i class="bi bi-info-circle me-1"></i>Close (cut) button is enforced for 10 seconds before user can dismiss.
        </small>
      </div>
    </div>
  </div>
</div>

<!-- ══════════════ BOTTOM: RECENT ADS PRESETS / HISTORY ══════════════ -->
<?php if (!empty($historyAds)): ?>
<div class="card shadow-sm mt-4">
  <div class="card-header d-flex align-items-center justify-content-between">
    <div class="d-flex align-items-center gap-2">
      <i class="bi bi-clock-history text-muted"></i>
      <span>Ad History &amp; Saved Presets</span>
    </div>
    <span class="badge-soft neutral"><?= count($historyAds) ?> saved</span>
  </div>
  <div class="card-body p-0">
    <ul class="list-group list-group-flush">
      <?php foreach ($historyAds as $h):
        $hId    = $h['id'];
        $hTitle = isset($h['title']) ? $h['title'] : 'Untitled';
        $hDesc  = isset($h['description']) ? $h['description'] : '';
        $hImg   = isset($h['imageUrl']) ? $h['imageUrl'] : '';
        $hUrl   = isset($h['redirectUrl']) ? $h['redirectUrl'] : '';
        $hSkip  = isset($h['skipSeconds']) ? (int)$h['skipSeconds'] : 5;
        $hDate  = isset($h['updatedAt']) ? fmt_date((int)($h['updatedAt'] / 1000)) : '—';
      ?>
      <li class="list-group-item d-flex align-items-center justify-content-between py-3 px-4 gap-3">
        <div class="d-flex align-items-center gap-3 min-w-0">
          <div style="width:48px;height:48px;border-radius:10px;background:#f1f5f9;display:grid;place-items:center;overflow:hidden;flex:none">
            <?php if ($hImg !== ''): ?>
              <img src="<?= e($hImg) ?>" alt="" style="width:100%;height:100%;object-fit:cover">
            <?php else: ?>
              <i class="bi bi-badge-ad text-muted fs-4"></i>
            <?php endif; ?>
          </div>
          <div class="min-w-0">
            <div class="fw-semibold text-truncate"><?= e($hTitle) ?></div>
            <div class="text-muted small text-truncate"><?= e($hDesc) ?></div>
            <div class="small text-muted mt-1">
              <i class="bi bi-clock me-1"></i><?= e($hDate) ?> &bull; <i class="bi bi-hourglass-split"></i> <?= $hSkip ?>s
              <?php if ($hUrl !== ''): ?>
                &bull; <a href="<?= e($hUrl) ?>" target="_blank" class="text-decoration-none text-muted"><i class="bi bi-link-45deg"></i>Link</a>
              <?php endif; ?>
            </div>
          </div>
        </div>

        <div class="d-flex align-items-center gap-2 flex-shrink-0">
          <form method="post" class="d-inline">
            <?= csrf_field() ?>
            <input type="hidden" name="_action" value="activate_history">
            <input type="hidden" name="id" value="<?= e($hId) ?>">
            <button type="submit" class="btn btn-sm btn-outline-primary" title="Make this ad active in the app">
              <i class="bi bi-play-circle me-1"></i>Set Active
            </button>
          </form>

          <form method="post" class="d-inline"
                data-confirm="Delete this ad preset from history?"
                data-confirm-title="Delete Preset"
                data-confirm-ok="Delete">
            <?= csrf_field() ?>
            <input type="hidden" name="_action" value="delete_history">
            <input type="hidden" name="id" value="<?= e($hId) ?>">
            <button type="submit" class="btn btn-sm btn-soft text-danger icon-btn" title="Delete">
              <i class="bi bi-trash3"></i>
            </button>
          </form>
        </div>
      </li>
      <?php endforeach; ?>
    </ul>
  </div>
</div>
<?php endif; ?>

<!-- ══════════════ INLINE SCRIPTS (Live Sync & 10s Simulation) ══════════════ -->
<script>
(function() {
  var inTitle     = document.getElementById('inputTitle');
  var inDesc      = document.getElementById('inputDesc');
  var inCustomImg = document.getElementById('inputCustomImg');
  var inImgFile   = document.getElementById('inputImageFile');
  var prevTitle   = document.getElementById('previewTitle');
  var prevDesc    = document.getElementById('previewDesc');
  var prevImg     = document.getElementById('previewImg');
  var prevHolder  = document.getElementById('previewImgPlaceholder');
  var btnRemoveImg= document.getElementById('btnRemoveImage');
  var existImgInp = document.getElementById('existingImageUrl');

  // Real-time title update
  if (inTitle && prevTitle) {
    inTitle.addEventListener('input', function() {
      prevTitle.textContent = this.value.trim() || 'Your Ad Title Here';
    });
  }

  // Real-time desc update
  if (inDesc && prevDesc) {
    inDesc.addEventListener('input', function() {
      prevDesc.textContent = this.value.trim() || 'Your promotional description will be displayed here for users opening the app.';
    });
  }

  // Real-time custom image URL update
  if (inCustomImg) {
    inCustomImg.addEventListener('input', function() {
      var url = this.value.trim();
      if (url) {
        prevImg.src = url;
        prevImg.style.display = 'block';
        prevHolder.style.display = 'none';
      }
    });
  }

  // File upload preview
  if (inImgFile) {
    inImgFile.addEventListener('change', function() {
      if (this.files && this.files[0]) {
        var reader = new FileReader();
        reader.onload = function(e) {
          prevImg.src = e.target.result;
          prevImg.style.display = 'block';
          prevHolder.style.display = 'none';
        };
        reader.readAsDataURL(this.files[0]);
      }
    });
  }

  // Remove existing image
  if (btnRemoveImg) {
    btnRemoveImg.addEventListener('click', function() {
      if (existImgInp) existImgInp.value = '';
      prevImg.src = '';
      prevImg.style.display = 'none';
      prevHolder.style.display = 'flex';
      this.closest('div').style.display = 'none';
    });
  }

  // 10s Timer simulation logic
  var timerPill  = document.getElementById('previewTimerPill');
  var closeBtn   = document.getElementById('previewCloseBtn');
  var secDisplay = document.getElementById('previewSeconds');
  var btnSim     = document.getElementById('btnSimulate');
  var simInterval= null;

  function runSimulation() {
    if (simInterval) clearInterval(simInterval);
    var remaining = 10;
    timerPill.style.display = 'flex';
    closeBtn.style.display  = 'none';
    secDisplay.textContent  = remaining;

    simInterval = setInterval(function() {
      remaining--;
      if (remaining <= 0) {
        clearInterval(simInterval);
        timerPill.style.display = 'none';
        closeBtn.style.display  = 'grid';
      } else {
        secDisplay.textContent = remaining;
      }
    }, 1000);
  }

  if (btnSim) {
    btnSim.addEventListener('click', runSimulation);
  }

  // Initial simulation run on page load
  runSimulation();
})();
</script>

<?php require __DIR__ . '/includes/footer.php'; ?>