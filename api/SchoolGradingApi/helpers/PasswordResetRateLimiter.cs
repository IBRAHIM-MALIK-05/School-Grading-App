namespace SchoolGradingApi.helpers
{
    // Thread-safe sliding-window rate limiter for POST /api/auth/password-reset-requests.
    // Evaluates BOTH normalized loginId and client IP identically for known and unknown accounts
    // so repeated-request throttling never reveals whether an account exists.
    public class PasswordResetRateLimiter
    {
        private readonly TimeSpan _window;
        private readonly int _maxPerAccount;
        private readonly int _maxPerIp;
        private readonly object _lock = new();
        private readonly Dictionary<string, Queue<DateTime>> _buckets = new();

        public PasswordResetRateLimiter(IConfiguration config)
        {
            var windowMinutes = config.GetValue("PasswordReset:WindowMinutes", 15);
            var maxPerAccount = config.GetValue("PasswordReset:MaxPerAccountPerWindow", 3);
            var maxPerIp = config.GetValue("PasswordReset:MaxPerIpPerWindow", 15);

            _window = TimeSpan.FromMinutes(Math.Max(1, windowMinutes));
            _maxPerAccount = Math.Max(1, maxPerAccount);
            _maxPerIp = Math.Max(1, maxPerIp);
        }

        public bool TryConsume(string ipKey, string normalizedLoginId)
        {
            var now = DateTime.UtcNow;
            var cutoff = now - _window;
            var ipBucket = $"ip:{ipKey}";
            var accountBucket = $"login:{normalizedLoginId}";

            lock (_lock)
            {
                PruneExpired(cutoff);

                var ipQueue = GetOrCreate(ipBucket);
                var accountQueue = GetOrCreate(accountBucket);

                if (ipQueue.Count >= _maxPerIp || accountQueue.Count >= _maxPerAccount)
                {
                    return false;
                }

                ipQueue.Enqueue(now);
                accountQueue.Enqueue(now);
                return true;
            }
        }

        private Queue<DateTime> GetOrCreate(string key)
        {
            if (!_buckets.TryGetValue(key, out var queue))
            {
                queue = new Queue<DateTime>();
                _buckets[key] = queue;
            }
            return queue;
        }

        private void PruneExpired(DateTime cutoff)
        {
            List<string>? emptyKeys = null;
            foreach (var (key, queue) in _buckets)
            {
                while (queue.Count > 0 && queue.Peek() <= cutoff)
                {
                    queue.Dequeue();
                }
                if (queue.Count == 0)
                {
                    emptyKeys ??= new List<string>();
                    emptyKeys.Add(key);
                }
            }

            if (emptyKeys != null)
            {
                foreach (var key in emptyKeys)
                {
                    _buckets.Remove(key);
                }
            }
        }
    }
}
