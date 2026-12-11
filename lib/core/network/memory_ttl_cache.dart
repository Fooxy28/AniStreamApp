/// Lightweight in-memory TTL cache for reducing API request volume.
library;

class _CacheEntry {
  const _CacheEntry({
    required this.value,
    required this.expiresAt,
  });

  final Object? value;
  final DateTime expiresAt;
}

/// Generic in-memory key-value cache with per-entry time-to-live (TTL).
class MemoryTtlCache {
  MemoryTtlCache({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final Map<String, _CacheEntry> _entries = <String, _CacheEntry>{};

  /// Returns the cached value for [key] if present, non-expired, and of type
  /// [T]. Automatically evicts expired entries on access.
  T? get<T>(String key) {
    final entry = _entries[key];
    if (entry == null) return null;

    if (!_clock().isBefore(entry.expiresAt)) {
      _entries.remove(key);
      return null;
    }

    final value = entry.value;
    if (value is T) {
      return value;
    }
    return null;
  }

  /// Stores [value] under [key] for [ttl]. If [ttl] is zero or negative, any
  /// existing entry for [key] is removed instead.
  void set<T>(String key, T value, Duration ttl) {
    if (ttl <= Duration.zero) {
      _entries.remove(key);
      return;
    }
    _entries[key] = _CacheEntry(
      value: value,
      expiresAt: _clock().add(ttl),
    );
  }

  /// Removes a single cached entry for [key].
  void invalidate(String key) {
    _entries.remove(key);
  }

  /// Removes all cached entries whose keys start with [prefix].
  void invalidatePrefix(String prefix) {
    _entries.removeWhere((key, _) => key.startsWith(prefix));
  }

  /// Clears all entries from the cache.
  void clear() {
    _entries.clear();
  }

  /// Number of entries currently stored (including un-evicted expired ones).
  int get length => _entries.length;
}
