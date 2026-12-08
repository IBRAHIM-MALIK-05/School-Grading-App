namespace SchoolGradingApi.entities
{
    // Table: device_tokens
    // Stores registered push notification tokens per user device (e.g. Android FCM).
    // Tokens are stored in TEXT (up to 4096 chars validated by the API) and deduplicated
    // via a SHA-256 hex digest (token_hash) so MySQL UNIQUE indexing works regardless of length.
    public class DeviceToken
    {
        public int Id { get; set; }

        public int UserId { get; set; }
        public AppUser? User { get; set; }

        public string Token { get; set; } = "";
        public string TokenHash { get; set; } = "";
        public string Platform { get; set; } = "android";
        public DateTime UpdatedAt { get; set; }
    }
}
