namespace SchoolGradingApi.entities
{
    // Table: password_reset_requests
    // Staff (teachers / VP) submit a password reset request from the Staff login screen.
    // The school Admin verifies identity through school records or in person before resetting.
    // Plaintext passwords are NEVER stored here.
    public class PasswordResetRequest
    {
        public int Id { get; set; }

        public int UserId { get; set; }
        public AppUser? User { get; set; }

        // "pending", "resolved", or "rejected"
        public string Status { get; set; } = "pending";

        // "user:{UserId}" while Status == "pending", NULL once resolved or rejected.
        // Enforces at most one open pending request per account via a MySQL UNIQUE index.
        public string? PendingKey { get; set; }

        public DateTime RequestedAt { get; set; } = DateTime.UtcNow;
        public DateTime? HandledAt { get; set; }

        public int? HandledByAdminId { get; set; }
        public AppUser? HandledByAdmin { get; set; }
    }
}
