<?php
// Output is plain text like: 12345|audio/area/ambient/marsh.mp3
header('Content-Type: text/plain; charset=UTF-8');

$roots = [
    'audio/',
    'avatars/',
    'compass/',
    'custom_rooms/',
    'environments/',
    'items/',
    'mobs/',
];

/**
 * Recursively list files under $base (relative to this script),
 * emitting "<size>|<relative path>\n" lines.
 */
function list_files_recursively(string $base): void {
    $base = rtrim(str_replace('\\', '/', $base), '/') . '/';
    if (!is_dir($base)) {
        return; // silently skip missing roots
    }

    $entries = @scandir($base);
    if ($entries === false) {
        return;
    }

    foreach ($entries as $entry) {
        if ($entry === '.' || $entry === '..') { continue; }

        $path = $base . $entry;                 // relative path we’ll emit
        $fsPath = $path;                        // same here; adjust only if you change to absolute
        // Normalise slashes for output consistency
        $path = str_replace('\\', '/', $path);

        // Skip symlinks for safety
        if (is_link($fsPath)) { continue; }

        if (is_dir($fsPath)) {
            // Recurse into subdirectory
            list_files_recursively($fsPath);
        } elseif (is_file($fsPath)) {
            // Maps belong to the server. The starter is already in the package.
            if (preg_match('/\.(?:map|ddmap|dat)$/i', $entry)) { continue; }
            $size = @filesize($fsPath);
            if ($size === false) { $size = 0; } // fall back rather than error
            echo $size . '|' . $path . "\n";
        }
        // Everything else (sockets, devices) is ignored
    }
}

// Walk all root folders
foreach ($roots as $root) {
    list_files_recursively($root);
}
