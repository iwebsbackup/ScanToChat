<?php
require __DIR__ . '/includes/auth.php';
require_login();

define('NOTE_SCREENS', [
    'notifications' => 'Notifications list',
    'home'          => 'Home',
    'privacy'       => 'Privacy Policy',
]);

function clean_url($u)
{
    $u = trim((string)$u);
    if ($u === '') return '';
    if (mb_strlen($u) > 500 || !preg_match('#^https?://[^\s]+$#i', $u) || !filter_var($u, FILTER_VALIDATE_URL)) return null;
    return $u;
}

function save_note_image($f)
{
    if (!$f || !isset($f['error']) || $f['error'] === UPLOAD_ERR_NO_FILE) return ['', null];
    if ($f['error'] !== UPLOAD_ERR_OK) return ['', 'Image upload failed (code ' . $f['error'] . ').'];
    if ($f['size'] > 2 * 1024 * 1024) return ['', 'Image too large. Max 2 MB.'];
    $info = @getimagesize($f['tmp_name']);
    if (!in_array(isset($info[2]) ? $info[2] : 0, [IMAGETYPE_JPEG, IMAGETYPE_PNG, IMAGETYPE_WEBP], true)) {
        return ['', 'Image must be JPG, PNG or WEBP.'];
    }
    if (!defined('IMGBB_API_KEY') || IMGBB_API_KEY === '') return ['', 'IMGBB_API_KEY not set.'];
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
        return ['', 'imgbb failed' . ($msg !== '' ? ': ' . $msg : ' (HTTP ' . $status . ')') . '.'];
    }
    return [$url, null];
}

function push_to_users($uids, $title, $body, $data, $image)
{
    $devices = 0; $failed = 0; $noToken = 0;
    foreach ($uids as $uid) {
        $tokens = [];
        try {
            $doc = fb()->getDoc('users/' . $uid . '/fcmTokens');
            if (is_array($doc)) {
                foreach (array_keys($doc) as $t) {
                    if ($t !== 'id') $tokens[] = (string)$t;
                }
            }
        } catch (Exception $e_) {}
        if (empty($tokens)) { $noToken++; continue; }
        foreach ($tokens as $token) {
            try { fb()->pushToToken($token, $title, $body, $data, $image); $devices++; }
            catch (Exception $e_) { $failed++; }
        }
    }
    return ['devices' => $devices, 'failed' => $failed, 'noToken' => $noToken];
}

// ── POST handlers ──────────────────────────────────────────────────────────
if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    csrf_check();
    $act = trim(isset($_POST['_action']) ? $_POST['_action'] : '');

    if ($act === 'add') {
        $title    = trim(isset($_POST['title'])  ? $_POST['title']  : '');
        $body     = trim(isset($_POST['body'])   ? $_POST['body']   : '');
        $screen   = trim(isset($_POST['screen']) ? $_POST['screen'] : 'notifications');
        $target   = trim(isset($_POST['target']) ? $_POST['target'] : 'all');
        $rawUrl   = trim(isset($_POST['url'])    ? $_POST['url']    : '');
        $sendPush = !empty($_POST['send_push']);

        if ($title === '' || $body === '') { flash('danger', 'Title and Body are required.'); header('Location: notifications.php'); exit; }
        $screens = NOTE_SCREENS;
        if (!array_key_exists($screen, $screens)) $screen = 'notifications';
        $urlClean = clean_url($rawUrl);
        if ($urlClean === null) { flash('danger', 'Invalid URL. Must start with https:// or http://'); header('Location: notifications.php'); exit; }

        $imgResult = save_note_image(isset($_FILES['image']) ? $_FILES['image'] : null);
        $imgUrl = $imgResult[0]; $imgErr = $imgResult[1];
        if ($imgErr !== null) { flash('danger', $imgErr); header('Location: notifications.php'); exit; }

        $userIds = [];
        if ($target === 'users') {
            $rawIds = trim(isset($_POST['user_ids']) ? $_POST['user_ids'] : '');
            foreach (preg_split('/[\s,]+/', $rawIds) as $uid) { $uid = trim($uid); if ($uid !== '') $userIds[] = $uid; }
            if (empty($userIds)) { flash('danger', 'Enter at least one User ID for "Selected users".'); header('Location: notifications.php'); exit; }
        }

        $doc = ['title' => $title, 'body' => $body, 'screen' => $screen, 'target' => $target, 'createdAt' => (int)(microtime(true) * 1000)];
        if ($urlClean !== '') $doc['url']      = $urlClean;
        if ($imgUrl   !== '') $doc['imageUrl'] = $imgUrl;
        if (!empty($userIds)) $doc['userIds']  = array_fill_keys($userIds, true);

        try { fb()->createDoc('notifications', $doc); }
        catch (Exception $ex) { flash('danger', 'DB error: ' . $ex->getMessage()); header('Location: notifications.php'); exit; }

        $pushMsg = '';
        if ($sendPush) {
            $fcmData = ['screen' => $screen];
            if ($urlClean !== '') $fcmData['url'] = $urlClean;
            try {
                if ($target === 'all') {
                    fb()->pushToTopic(FCM_TOPIC, $title, $body, $fcmData, $imgUrl);
                    $pushMsg = ' Push sent to all users.';
                } else {
                    $res = push_to_users($userIds, $title, $body, $fcmData, $imgUrl);
                    $pushMsg = ' Push sent to ' . $res['devices'] . ' device(s).';
                    if ($res['failed'])  $pushMsg .= ' ' . $res['failed'] . ' failed.';
                    if ($res['noToken']) $pushMsg .= ' ' . $res['noToken'] . ' had no token.';
                }
            } catch (Exception $ex) { $pushMsg = ' Push error: ' . $ex->getMessage(); }
        }
        flash('success', 'Notification added.' . $pushMsg); header('Location: notifications.php'); exit;
    }

    if ($act === 'edit') {
        $id     = trim(isset($_POST['id'])     ? $_POST['id']     : '');
        $title  = trim(isset($_POST['title'])  ? $_POST['title']  : '');
        $body   = trim(isset($_POST['body'])   ? $_POST['body']   : '');
        $screen = trim(isset($_POST['screen']) ? $_POST['screen'] : 'notifications');
        $rawUrl = trim(isset($_POST['url'])    ? $_POST['url']    : '');
        if ($id === '')              { flash('danger', 'Invalid notification ID.'); header('Location: notifications.php'); exit; }
        if ($title === '' || $body === '') { flash('danger', 'Title and Body are required.'); header('Location: notifications.php'); exit; }
        $screens = NOTE_SCREENS;
        if (!array_key_exists($screen, $screens)) $screen = 'notifications';
        $urlClean = clean_url($rawUrl);
        if ($urlClean === null) { flash('danger', 'Invalid URL.'); header('Location: notifications.php'); exit; }
        try { fb()->setDoc('notifications/' . $id, ['title' => $title, 'body' => $body, 'screen' => $screen, 'url' => $urlClean]); }
        catch (Exception $ex) { flash('danger', 'DB error: ' . $ex->getMessage()); header('Location: notifications.php'); exit; }
        flash('success', 'Notification updated.'); header('Location: notifications.php'); exit;
    }

    if ($act === 'delete') {
        $id = trim(isset($_POST['id']) ? $_POST['id'] : '');
        if ($id === '') { flash('danger', 'Cannot delete: empty ID.'); header('Location: notifications.php'); exit; }
        try { fb()->deleteDoc('notifications/' . rawurlencode($id)); }
        catch (Exception $ex) { flash('danger', 'Delete error: ' . $ex->getMessage()); header('Location: notifications.php'); exit; }
        flash('success', 'Notification deleted.'); header('Location: notifications.php'); exit;
    }

    header('Location: notifications.php'); exit;
}

// ── Load data ──────────────────────────────────────────────────────────────
function _notif_sort($a, $b) { return (isset($b['createdAt']) ? (int)$b['createdAt'] : 0) - (isset($a['createdAt']) ? (int)$a['createdAt'] : 0); }
function _user_sort($a, $b)  { return strcmp($a['name'], $b['name']); }

function load_notifications()
{
    $raw = null;
    try { $raw = fb()->getRaw('notifications'); } catch (Exception $e_) {}
    if (!is_array($raw)) return [];
    $items = [];
    foreach ($raw as $k => $v) {
        $k = (string)$k;
        if (!is_array($v)) { try { fb()->deleteDoc('notifications/' . rawurlencode($k)); } catch (Exception $e_) {} continue; }
        $t = trim((string)(isset($v['title']) ? $v['title'] : ''));
        $b = trim((string)(isset($v['body'])  ? $v['body']  : ''));
        if ($t === '' && $b === '') { try { fb()->deleteDoc('notifications/' . rawurlencode($k)); } catch (Exception $e_) {} continue; }
        $v['id'] = $k;
        $items[] = $v;
    }
    usort($items, '_notif_sort');
    return $items;
}

$notifications = load_notifications();
$flashes       = flash_pull();

$allUsers = [];
try {
    $usersRaw = fb()->getRaw('users');
    if (is_array($usersRaw)) {
        foreach ($usersRaw as $uid => $u) {
            if (!is_array($u)) continue;
            $allUsers[] = ['uid' => (string)$uid, 'name' => trim((string)(isset($u['name']) ? $u['name'] : '')), 'email' => trim((string)(isset($u['email']) ? $u['email'] : ''))];
        }
        usort($allUsers, '_user_sort');
    }
} catch (Exception $e_) {}

$pageTitle = 'Manage Notifications';
$active    = 'notifications';
require __DIR__ . '/includes/header.php';
?>

<!-- flash → snackbar -->
<?php foreach ($flashes as $fl): ?>
<script>document.addEventListener('DOMContentLoaded', function(){ snack(<?= json_encode($fl['type'], JSON_HEX_TAG) ?>, <?= json_encode($fl['msg'], JSON_HEX_TAG|JSON_HEX_QUOT|JSON_HEX_APOS|JSON_HEX_AMP) ?>); });</script>
<?php endforeach; ?>

<!-- Page header -->
<div class="page-head">
  <div>
    <h1>Notifications <span class="badge-soft neutral align-middle ms-1"><?= count($notifications) ?></span></h1>
    <p>Push messages to all users or selected users of the app.</p>
  </div>
  <button class="btn btn-brand" data-bs-toggle="modal" data-bs-target="#addModal">
    <i class="bi bi-plus-lg me-1"></i>New Notification
  </button>
</div>

<!-- List card -->
<div class="card">
<?php if (empty($notifications)): ?>
  <div class="empty">
    <i class="bi bi-bell-slash"></i>
    <p>No notifications yet.<br><a href="#" data-bs-toggle="modal" data-bs-target="#addModal">Create your first one</a></p>
  </div>
<?php else: ?>
  <?php foreach ($notifications as $n):
    $nId     = $n['id'];
    $nTitle  = isset($n['title'])    ? $n['title']    : '';
    $nBody   = isset($n['body'])     ? $n['body']     : '';
    $nScreen = isset($n['screen'])   ? $n['screen']   : 'notifications';
    $nTarget = isset($n['target'])   ? $n['target']   : 'all';
    $nUrl    = isset($n['url'])      ? $n['url']      : '';
    $nImg    = isset($n['imageUrl']) ? $n['imageUrl'] : '';
    $nDate   = isset($n['createdAt']) ? fmt_date((int)($n['createdAt'] / 1000)) : '—';
    $screens = NOTE_SCREENS;
    $screenLabel = isset($screens[$nScreen]) ? $screens[$nScreen] : $nScreen;
  ?>
  <div class="note-item">
    <!-- Icon / image -->
    <div class="note-ico<?= $nImg !== '' ? ' p-0 overflow-hidden' : '' ?>" style="border-radius:12px">
      <?php if ($nImg !== ''): ?>
        <img src="<?= e($nImg) ?>" alt="" style="width:42px;height:42px;object-fit:cover;border-radius:12px;">
      <?php else: ?>
        <i class="bi bi-bell-fill"></i>
      <?php endif; ?>
    </div>

    <!-- Body -->
    <div class="note-body">
      <div class="t"><?= e($nTitle) ?></div>
      <div class="m mt-1"><?= e($nBody) ?></div>
      <div class="d-flex flex-wrap align-items-center gap-2 mt-2">
        <span class="badge-soft neutral" style="font-size:.72rem"><i class="bi bi-clock me-1"></i><?= e($nDate) ?></span>
        <?php if ($nTarget === 'all'): ?>
          <span class="badge-soft ok" style="font-size:.72rem"><i class="bi bi-broadcast me-1"></i>All users</span>
        <?php else: ?>
          <span class="badge-soft neutral" style="font-size:.72rem;background:#ede9fe;color:#6d28d9"><i class="bi bi-people me-1"></i>Selected users</span>
        <?php endif; ?>
        <span class="badge-soft neutral" style="font-size:.72rem"><i class="bi bi-phone me-1"></i><?= e($screenLabel) ?></span>
        <?php if ($nUrl !== ''): ?>
          <span class="badge-soft neutral" style="font-size:.72rem"><i class="bi bi-link-45deg me-1"></i>Has link</span>
        <?php endif; ?>

      </div>
    </div>

    <!-- Actions -->
    <div class="note-actions">
      <button type="button" class="btn btn-soft icon-btn"
        title="Edit"
        data-bs-toggle="modal" data-bs-target="#editModal"
        data-id="<?= e($nId) ?>"
        data-title="<?= e($nTitle) ?>"
        data-body="<?= e($nBody) ?>"
        data-screen="<?= e($nScreen) ?>"
        data-url="<?= e($nUrl) ?>">
        <i class="bi bi-pencil"></i>
      </button>
      <form method="post" class="d-inline"
        data-confirm="Delete &ldquo;<?= e(mb_strimwidth($nTitle, 0, 40, '…')) ?>&rdquo;?"
        data-confirm-title="Delete Notification"
        data-confirm-ok="Delete">
        <?= csrf_field() ?>
        <input type="hidden" name="_action" value="delete">
        <input type="hidden" name="id" value="<?= e($nId) ?>">
        <button type="submit" class="btn btn-soft icon-btn" title="Delete" style="color:#dc2626">
          <i class="bi bi-trash3"></i>
        </button>
      </form>
    </div>
  </div>
  <?php endforeach; ?>
<?php endif; ?>
</div>

<!-- ═══════ ADD MODAL ═══════ -->
<div class="modal fade" id="addModal" tabindex="-1" aria-labelledby="addModalLabel" aria-hidden="true">
  <div class="modal-dialog modal-lg modal-dialog-scrollable">
    <div class="modal-content">
      <form method="post" enctype="multipart/form-data" data-progress>
        <?= csrf_field() ?>
        <input type="hidden" name="_action" value="add">

        <div class="modal-header border-0 pb-0">
          <div class="d-flex align-items-center gap-3">
            <div class="stat-icon" style="width:44px;height:44px;font-size:1.3rem">
              <i class="bi bi-bell-plus"></i>
            </div>
            <div>
              <h5 class="modal-title fw-bold mb-0" id="addModalLabel">New Notification</h5>
              <p class="text-muted mb-0" style="font-size:.82rem">Fill in the details and choose your audience</p>
            </div>
          </div>
          <button type="button" class="btn-close" data-bs-dismiss="modal"></button>
        </div>

        <div class="modal-body pt-3">
          <div class="row g-3">
            <div class="col-12">
              <label class="form-label">Title <span class="text-danger">*</span></label>
              <input type="text" name="title" class="form-control" placeholder="e.g. App Update Available" maxlength="200" required autofocus>
            </div>
            <div class="col-12">
              <label class="form-label">Body / Message <span class="text-danger">*</span></label>
              <textarea name="body" class="form-control" rows="3" placeholder="Short message shown in the notification" maxlength="500" required></textarea>
            </div>

            <div class="col-sm-6">
              <label class="form-label">Opens Screen</label>
              <select name="screen" class="form-select">
                <?php foreach (NOTE_SCREENS as $key => $label): ?>
                <option value="<?= e($key) ?>"><?= e($label) ?></option>
                <?php endforeach; ?>
              </select>
            </div>
            <div class="col-sm-6">
              <label class="form-label">Send To</label>
              <select name="target" class="form-select" id="addTarget">
                <option value="all">All users</option>
                <option value="users">Selected users only</option>
              </select>
            </div>

            <!-- Selected users -->
            <div class="col-12" id="addUserIdsRow" style="display:none">
              <label class="form-label">Search & Add Users</label>

              <!-- Search box -->
              <div class="input-icon mb-2">
                <i class="bi bi-search"></i>
                <input type="text" id="userSearch" class="form-control" placeholder="Search by name or email…" autocomplete="off">
              </div>

              <!-- Search results dropdown -->
              <div id="userSearchResults" class="border rounded-3 overflow-hidden mb-3" style="display:none;max-height:180px;overflow-y:auto;background:#fff;box-shadow:0 4px 16px rgba(15,23,42,.08)">
                <?php foreach ($allUsers as $u): ?>
                <div class="user-result-item d-flex align-items-center gap-2 px-3 py-2"
                  style="cursor:pointer;border-bottom:1px solid var(--line);transition:background .12s"
                  data-uid="<?= e($u['uid']) ?>"
                  data-email="<?= e($u['email']) ?>"
                  data-name="<?= e($u['name']) ?>"
                  data-search="<?= e(strtolower($u['name'] . ' ' . $u['email'])) ?>">
                  <div class="avatar-ph" style="width:32px;height:32px;font-size:.8rem;flex:none">
                    <?= e(mb_strtoupper(mb_substr($u['name'] ? $u['name'] : $u['email'], 0, 1))) ?>
                  </div>
                  <div style="min-width:0">
                    <div style="font-size:.85rem;font-weight:600"><?= e($u['name'] ? $u['name'] : $u['email']) ?></div>
                    <div style="font-size:.75rem;color:var(--muted)"><?= e($u['email']) ?></div>
                  </div>
                  <i class="bi bi-plus-circle ms-auto" style="color:var(--brand-dark)"></i>
                </div>
                <?php endforeach; ?>
              </div>

              <!-- Added users chips -->
              <div id="addedUsersBox" class="d-flex flex-wrap gap-2 mb-2" style="min-height:36px"></div>
              <p class="text-muted mb-1" style="font-size:.8rem" id="addedUsersEmpty">No users added yet. Search above to add.</p>

              <!-- Hidden real input (UIDs, submitted with form) -->
              <input type="hidden" name="user_ids" id="addUserIds">
            </div>

            <div class="col-sm-7">
              <label class="form-label">Link URL <small class="text-muted">(optional)</small></label>
              <div class="input-icon">
                <i class="bi bi-link-45deg"></i>
                <input type="url" name="url" class="form-control" placeholder="https://...">
              </div>
            </div>
            <div class="col-sm-5">
              <label class="form-label">Image <small class="text-muted">JPG/PNG/WEBP ≤2 MB</small></label>
              <input type="file" name="image" class="form-control" accept="image/jpeg,image/png,image/webp">
            </div>

            <div class="col-12">
              <div class="rounded-3 p-3 d-flex align-items-center gap-3" style="background:#f1fdf5;border:1px solid #bbf7d0">
                <div class="form-check form-switch mb-0">
                  <input class="form-check-input" type="checkbox" name="send_push" id="addSendPush" value="1" checked>
                  <label class="form-check-label fw-semibold" for="addSendPush" style="color:#166534">
                    <i class="bi bi-send me-1"></i>Send push notification to device(s)
                  </label>
                </div>
                <span class="text-muted ms-auto" style="font-size:.8rem">Delivers instantly via FCM</span>
              </div>
            </div>
          </div>
        </div>

        <div class="modal-footer border-0 pt-0">
          <button type="button" class="btn btn-soft" data-bs-dismiss="modal">Cancel</button>
          <button type="submit" class="btn btn-brand"><i class="bi bi-send me-1"></i>Publish</button>
        </div>
      </form>
    </div>
  </div>
</div>

<!-- ═══════ EDIT MODAL ═══════ -->
<div class="modal fade" id="editModal" tabindex="-1" aria-labelledby="editModalLabel" aria-hidden="true">
  <div class="modal-dialog modal-dialog-scrollable">
    <div class="modal-content">
      <form method="post">
        <?= csrf_field() ?>
        <input type="hidden" name="_action" value="edit">
        <input type="hidden" name="id" id="editId">

        <div class="modal-header border-0 pb-0">
          <div class="d-flex align-items-center gap-3">
            <div class="stat-icon" style="width:44px;height:44px;font-size:1.3rem">
              <i class="bi bi-pencil-square"></i>
            </div>
            <div>
              <h5 class="modal-title fw-bold mb-0" id="editModalLabel">Edit Notification</h5>
              <p class="text-muted mb-0" style="font-size:.82rem">Changes save immediately to the database</p>
            </div>
          </div>
          <button type="button" class="btn-close" data-bs-dismiss="modal"></button>
        </div>

        <div class="modal-body pt-3">
          <div class="row g-3">
            <div class="col-12">
              <label class="form-label">Title <span class="text-danger">*</span></label>
              <input type="text" name="title" id="editTitle" class="form-control" maxlength="200" required>
            </div>
            <div class="col-12">
              <label class="form-label">Body / Message <span class="text-danger">*</span></label>
              <textarea name="body" id="editBody" class="form-control" rows="3" maxlength="500" required></textarea>
            </div>
            <div class="col-sm-6">
              <label class="form-label">Opens Screen</label>
              <select name="screen" id="editScreen" class="form-select">
                <?php foreach (NOTE_SCREENS as $key => $label): ?>
                <option value="<?= e($key) ?>"><?= e($label) ?></option>
                <?php endforeach; ?>
              </select>
            </div>
            <div class="col-sm-6">
              <label class="form-label">Link URL <small class="text-muted">(optional)</small></label>
              <div class="input-icon">
                <i class="bi bi-link-45deg"></i>
                <input type="url" name="url" id="editUrl" class="form-control" placeholder="https://...">
              </div>
            </div>
          </div>
        </div>

        <div class="modal-footer border-0 pt-0">
          <button type="button" class="btn btn-soft" data-bs-dismiss="modal">Cancel</button>
          <button type="submit" class="btn btn-brand"><i class="bi bi-check2 me-1"></i>Save Changes</button>
        </div>
      </form>
    </div>
  </div>
</div>

<script>
// Edit modal populate
document.getElementById('editModal').addEventListener('show.bs.modal', function (e) {
    var btn = e.relatedTarget;
    document.getElementById('editId').value    = btn.getAttribute('data-id')     || '';
    document.getElementById('editTitle').value = btn.getAttribute('data-title')  || '';
    document.getElementById('editBody').value  = btn.getAttribute('data-body')   || '';
    document.getElementById('editUrl').value   = btn.getAttribute('data-url')    || '';
    var sc  = btn.getAttribute('data-screen') || '';
    var sel = document.getElementById('editScreen');
    if (sel) {
        for (var i = 0; i < sel.options.length; i++) {
            sel.options[i].selected = (sel.options[i].value === sc);
        }
    }
});

// Show/hide user-ids row + user search
(function () {
    var targetSel = document.getElementById('addTarget');
    var row       = document.getElementById('addUserIdsRow');
    if (!targetSel || !row) return;
    targetSel.addEventListener('change', function () {
        row.style.display = this.value === 'users' ? '' : 'none';
    });

    // ── Search ──
    var searchInput  = document.getElementById('userSearch');
    var resultsBox   = document.getElementById('userSearchResults');
    var allItems     = resultsBox ? resultsBox.querySelectorAll('.user-result-item') : [];

    // Tracks selected: uid → email
    var selected = {};

    function renderChips() {
        var box   = document.getElementById('addedUsersBox');
        var empty = document.getElementById('addedUsersEmpty');
        var inp   = document.getElementById('addUserIds');
        box.innerHTML = '';
        var uids = Object.keys(selected);
        if (uids.length === 0) {
            empty.style.display = '';
            inp.value = '';
            return;
        }
        empty.style.display = 'none';
        uids.forEach(function(uid) {
            var chip = document.createElement('span');
            chip.className = 'badge-soft ok d-inline-flex align-items-center gap-1';
            chip.style.cssText = 'padding:.35rem .75rem;border-radius:999px;font-size:.8rem;font-weight:500';
            chip.innerHTML =
                '<i class="bi bi-person-check" style="font-size:.85rem"></i>' +
                '<span>' + selected[uid].replace(/</g,'&lt;') + '</span>' +
                '<button type="button" style="border:0;background:none;padding:0 0 0 4px;line-height:1;color:inherit;font-size:1rem" data-uid="' + uid + '" title="Remove">&times;</button>';
            chip.querySelector('button').addEventListener('click', function() {
                delete selected[this.getAttribute('data-uid')];
                renderChips();
            });
            box.appendChild(chip);
        });
        inp.value = uids.join(',');
    }

    function addUser(uid, email) {
        if (!selected[uid]) {
            selected[uid] = email;
            renderChips();
        }
        // hide results, clear search
        if (searchInput) searchInput.value = '';
        if (resultsBox)  resultsBox.style.display = 'none';
    }

    if (searchInput && resultsBox) {
        searchInput.addEventListener('input', function () {
            var q = this.value.trim().toLowerCase();
            if (q === '') { resultsBox.style.display = 'none'; return; }
            var anyVisible = false;
            for (var i = 0; i < allItems.length; i++) {
                var s = (allItems[i].getAttribute('data-search') || '').toLowerCase();
                var show = s.indexOf(q) !== -1;
                allItems[i].style.display = show ? '' : 'none';
                if (show) anyVisible = true;
            }
            resultsBox.style.display = anyVisible ? '' : 'none';
        });

        for (var i = 0; i < allItems.length; i++) {
            (function(item) {
                item.addEventListener('mouseenter', function() { this.style.background = '#f1fdf5'; });
                item.addEventListener('mouseleave', function() { this.style.background = ''; });
                item.addEventListener('click', function() {
                    addUser(
                        this.getAttribute('data-uid'),
                        this.getAttribute('data-email')
                    );
                });
            })(allItems[i]);
        }

        // close results on outside click
        document.addEventListener('click', function(e) {
            if (!row.contains(e.target)) resultsBox.style.display = 'none';
        });
    }

    // reset state when modal closes
    var addModal = document.getElementById('addModal');
    if (addModal) {
        addModal.addEventListener('hidden.bs.modal', function() {
            selected = {};
            renderChips();
            if (searchInput) searchInput.value = '';
            if (resultsBox)  resultsBox.style.display = 'none';
        });
    }
})();
</script>

<?php require __DIR__ . '/includes/footer.php'; ?>
