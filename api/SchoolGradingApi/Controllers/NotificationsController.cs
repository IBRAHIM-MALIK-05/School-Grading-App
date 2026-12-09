using System.Data;
using System.Security.Cryptography;
using System.Text;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using MySql.Data.MySqlClient;
using SchoolGradingApi.database;
using SchoolGradingApi.Dtos;
using SchoolGradingApi.entities;
using SchoolGradingApi.helpers;

namespace SchoolGradingApi.Controllers
{
    // The Notification Bell: our own notifications stored in MySQL, plus best-effort FCM Android push.
    // MySQL remains the source of truth even if FCM is unavailable or a user denies device notifications.
    [Route("api/notifications")]
    public class NotificationsController : AppControllerBase
    {
        // A Class Teacher cannot send the same subject another reminder while the last one
        // is still unread and younger than this (stops spamming).
        private const int ReminderCooldownMinutes = 60;
        private const int MaxDeviceTokenLength = 4096;

        private readonly IFcmPushSender _push;
        private readonly IConfiguration _config;
        private readonly ILogger<NotificationsController> _logger;

        public NotificationsController(
            AppDbContext db,
            IFcmPushSender push,
            IConfiguration config,
            ILogger<NotificationsController> logger)
            : base(db)
        {
            _push = push;
            _config = config;
            _logger = logger;
        }

        // My notifications. Reminders about a subject of a soft-deleted class are hidden.
        private IQueryable<Notification> VisibleNotifications(int userId)
        {
            var deletedClassAssignmentIds = _db.TeachingAssignments
                .IgnoreQueryFilters()
                .Where(a => a.SchoolClass!.isDeleted)
                .Select(a => a.Id)
                .ToList();

            return _db.Notifications.Where(n => n.RecipientUserId == userId &&
                n.Type != DeadlineReminders.Daily &&
                (n.AssignmentId == null || !deletedClassAssignmentIds.Contains(n.AssignmentId.Value)));
        }

        private async Task<FcmBatchResult> SendPushAndPruneAsync(
            int recipientUserId, Notification notification, CancellationToken ct)
        {
            List<DeviceToken> devices;
            try
            {
                devices = _db.DeviceTokens
                    .AsNoTracking()
                    .Where(d => d.UserId == recipientUserId)
                    .ToList();
            }
            catch (Exception ex)
            {
                _logger.LogWarning(ex, "Failed to query device tokens for notification {NotificationId}.", notification.Id);
                return new FcmBatchResult(FcmPushOutcome.Failed, 0, 0, new List<string>());
            }

            if (devices.Count == 0)
            {
                return new FcmBatchResult(FcmPushOutcome.NoDevices, 0, 0, new List<string>());
            }

            var payload = new FcmPushPayload(
                notification.Id,
                notification.Type,
                notification.IsUrgent);

            FcmBatchResult result;
            try
            {
                result = await _push.SendAsync(devices, payload, ct);
            }
            catch (Exception ex)
            {
                _logger.LogWarning(ex, "Unexpected push sender error for notification {NotificationId}.", notification.Id);
                return new FcmBatchResult(FcmPushOutcome.Failed, 0, devices.Count, new List<string>());
            }

            if (result.InvalidTokenHashes.Count > 0)
            {
                try
                {
                    foreach (var hash in result.InvalidTokenHashes.Distinct())
                    {
                        _db.Database.ExecuteSql($"DELETE FROM device_tokens WHERE token_hash = {hash}");
                    }
                }
                catch (Exception ex)
                {
                    _logger.LogWarning(ex, "Failed to prune invalid device tokens for notification {NotificationId}.", notification.Id);
                }
            }

            return result;
        }

        private async Task CreateAndPushReadReceiptAsync(
            Notification reminder, AppUser recipient, DateTime readAtUtc, CancellationToken ct)
        {
            if (reminder.Type != DeadlineReminders.ClassTeacherReminder || reminder.SenderUserId == null)
                return;

            int senderId = reminder.SenderUserId.Value;
            var sender = _db.Users.AsNoTracking().FirstOrDefault(u => u.Id == senderId);
            if (sender == null) return;

            var assignment = reminder.AssignmentId == null
                ? null
                : _db.TeachingAssignments
                    .IgnoreQueryFilters()
                    .Include(a => a.SchoolClass)
                    .Include(a => a.Subject)
                    .AsNoTracking()
                    .FirstOrDefault(a => a.Id == reminder.AssignmentId.Value);

            string className = assignment?.SchoolClass != null
                ? DtoMapper.ClassName(assignment.SchoolClass)
                : "your class";
            string subjectName = assignment?.Subject?.Name ?? "subject";

            var receipt = new Notification
            {
                RecipientUserId = senderId,
                SenderUserId = recipient.Id,
                Type = DeadlineReminders.ReminderReadReceipt,
                Title = $"Marked read — {className} ({subjectName})",
                Message = $"{recipient.FullName} marked your {subjectName} reminder for {className} read.",
                IsUrgent = false,
                IsRead = false,
                ReadAt = null,
                CreatedAt = readAtUtc,
                NotificationDate = SchoolClock.Today,
                AssignmentId = reminder.AssignmentId,
                RelatedNotificationId = reminder.Id,
                DedupKey = $"receipt:{reminder.Id}"
            };

            _db.Notifications.Add(receipt);
            try
            {
                _db.SaveChanges();
            }
            catch (DbUpdateException ex) when (ex.InnerException is MySqlException mysql && mysql.Number == 1062)
            {
                // Deduplicated at DB level: a concurrent read already created this receipt.
                _db.Entry(receipt).State = EntityState.Detached;
                return;
            }

            await SendPushAndPruneAsync(senderId, receipt, ct);
        }

        // 34) GET /api/notifications  -> my notifications, newest first.
        //     For a teacher it first runs the automatic Result Date check and pushes any newly created reminder.
        [HttpGet]
        public async Task<IActionResult> GetMine(CancellationToken ct)
        {
            var me = GetCurrentUser();
            if (me == null) return NotLoggedIn();
            if (me.MustChangePassword) return MustChangePasswordFirst();

            var createdDeadline = DeadlineReminders.CreateIfDue(_db, me);
            if (createdDeadline != null)
            {
                await SendPushAndPruneAsync(me.Id, createdDeadline, ct);
            }

            var items = VisibleNotifications(me.Id)
                .Include(n => n.SenderUser)
                .OrderByDescending(n => n.CreatedAt).ThenByDescending(n => n.Id)
                .Take(50)
                .ToList();

            var settings = _db.SchoolSettings.AsNoTracking().FirstOrDefault(s => s.Id == 1);
            var resultDate = settings?.ResultDate;

            return Ok(new NotificationListDto
            {
                UnreadCount = VisibleNotifications(me.Id).Count(n => !n.IsRead),
                ResultDate = resultDate,
                DaysRemaining = resultDate == null ? null : SchoolClock.DaysUntil(resultDate.Value),
                ExamName = ActiveExam.Clean(settings?.ExamName),
                Items = items.Select(n => new NotificationDto
                {
                    Id = n.Id,
                    Type = n.Type,
                    Title = n.Title,
                    Message = n.Message,
                    IsUrgent = n.IsUrgent,
                    IsRead = n.IsRead,
                    ReadAt = n.ReadAt,
                    CreatedAt = n.CreatedAt,
                    NotificationDate = n.NotificationDate,
                    SenderName = n.SenderUser?.FullName,
                    AssignmentId = n.AssignmentId
                }).ToList()
            });
        }

        // 35) POST /api/notifications/remind  -> the Class Teacher nudges ONE subject teacher
        [HttpPost("remind")]
        public async Task<IActionResult> Remind(RemindDto dto, CancellationToken ct)
        {
            var me = GetCurrentUser();
            if (me == null) return NotLoggedIn();
            if (me.MustChangePassword) return MustChangePasswordFirst();

            var note = (dto.Message ?? "").Trim();
            if (note.Length > 200)
                return Error(400, "The note can be at most 200 characters.");

            Notification notification;
            string teacherFullName;
            string subjectName;

            // Lock the assignment row so two concurrent remind requests cannot both pass the 60-minute cooldown.
            using (var transaction = _db.Database.BeginTransaction(IsolationLevel.ReadCommitted))
            {
                var locked = _db.Database
                    .SqlQueryRaw<int>("SELECT Id AS `Value` FROM teaching_assignments WHERE Id = {0} FOR UPDATE", dto.AssignmentId)
                    .AsEnumerable()
                    .ToList();
                if (locked.Count == 0) return Error(404, "Assignment not found.");

                // Include(SchoolClass) also hides subjects of soft-deleted classes (query filter)
                var assignment = _db.TeachingAssignments
                    .Include(a => a.SchoolClass)
                    .Include(a => a.Subject)
                    .Include(a => a.Teacher)
                    .FirstOrDefault(a => a.Id == dto.AssignmentId);
                if (assignment == null || assignment.SchoolClass == null) return Error(404, "Assignment not found.");

                var schoolClass = assignment.SchoolClass;
                var subject = assignment.Subject!;
                string className = DtoMapper.ClassName(schoolClass);

                // Only the Class Teacher of THIS class (not its subject teachers, other teachers, VP or Admin)
                if (me.Role != "teacher" || schoolClass.ClassTeacherId != me.Id)
                    return Error(403, "Only the Class Teacher of " + className + " can send reminders for its subjects.");

                if (assignment.TeacherId == me.Id)
                    return Error(400, subject.Name + " in " + className + " is your own subject.");

                if (assignment.SubmittedAt != null)
                    return Error(409, "Marks for " + subject.Name + " have already been submitted.");

                var teacher = assignment.Teacher;   // null if that teacher was soft-deleted
                if (teacher == null)
                    return Error(409, "The teacher of " + subject.Name + " in " + className + " is no longer active.");

                // Anti-spam: the previous reminder for this subject is still unread and recent
                var since = DateTime.UtcNow.AddMinutes(-ReminderCooldownMinutes);
                bool stillWaiting = _db.Notifications.Any(n => n.AssignmentId == assignment.Id &&
                    n.Type == DeadlineReminders.ClassTeacherReminder && !n.IsRead && n.CreatedAt >= since);
                if (stillWaiting)
                    return Error(429, "A reminder for " + subject.Name + " was sent less than " + ReminderCooldownMinutes +
                                      " minutes ago and " + teacher.FullName + " has not read it yet.");

                string message = me.FullName + ", the Class Teacher of " + className + ", is waiting for your " +
                                 subject.Name + " marks for " + className + ".";
                if (note != "")
                    message += " Note: " + note;

                notification = new Notification
                {
                    RecipientUserId = teacher.Id,
                    SenderUserId = me.Id,
                    Type = DeadlineReminders.ClassTeacherReminder,
                    Title = "Marks Reminder — " + className + " (" + subject.Name + ")",
                    Message = message,
                    IsUrgent = false,
                    IsRead = false,
                    ReadAt = null,
                    CreatedAt = DateTime.UtcNow,
                    NotificationDate = SchoolClock.Today,
                    AssignmentId = assignment.Id
                };
                _db.Notifications.Add(notification);
                _db.SaveChanges();
                transaction.Commit();

                teacherFullName = teacher.FullName;
                subjectName = subject.Name;
            }

            var push = await SendPushAndPruneAsync(notification.RecipientUserId, notification, ct);
            string pushStatus = push.Outcome switch
            {
                FcmPushOutcome.Sent => "sent",
                FcmPushOutcome.NoDevices => "no_devices",
                FcmPushOutcome.Disabled => "disabled",
                _ => "failed"
            };
            string responseMessage = push.Outcome == FcmPushOutcome.Sent
                ? "Reminder sent to " + teacherFullName + " for " + subjectName + "."
                : "Reminder saved in the app for " + teacherFullName + " (" + subjectName + "), but phone push could not be confirmed.";

            return StatusCode(201, new
            {
                id = notification.Id,
                message = responseMessage,
                pushStatus,
                pushDeliveredCount = push.DeliveredCount
            });
        }

        // 36) PUT /api/notifications/{id}/read  -> mark ONE of my notifications as read (idempotent)
        [HttpPut("{id:int}/read")]
        public async Task<IActionResult> MarkRead(int id, CancellationToken ct)
        {
            var me = GetCurrentUser();
            if (me == null) return NotLoggedIn();
            if (me.MustChangePassword) return MustChangePasswordFirst();

            // Someone else's notification looks exactly like a missing one (404)
            var notification = _db.Notifications
                .AsNoTracking()
                .FirstOrDefault(n => n.Id == id && n.RecipientUserId == me.Id);
            if (notification == null) return Error(404, "Notification not found.");

            var now = DateTime.UtcNow;
            // Only unread rows get read_at; already-read / auto-cleared legacy rows are never retroactively stamped.
            int claimed = _db.Database.ExecuteSql(
                $"UPDATE notifications SET IsRead = 1, read_at = {now} WHERE Id = {id} AND RecipientUserId = {me.Id} AND IsRead = 0 AND read_at IS NULL");

            if (claimed == 1)
            {
                await CreateAndPushReadReceiptAsync(notification, me, now, ct);
            }

            var currentReadAt = claimed == 1
                ? now
                : _db.Notifications.AsNoTracking().Where(n => n.Id == id).Select(n => n.ReadAt).FirstOrDefault();

            return Ok(new
            {
                message = "Marked as read.",
                unreadCount = VisibleNotifications(me.Id).Count(n => !n.IsRead),
                readAt = currentReadAt
            });
        }

        // 37) PUT /api/notifications/read-all  -> mark ALL my unread notifications as read (idempotent)
        [HttpPut("read-all")]
        public async Task<IActionResult> MarkAllRead(CancellationToken ct)
        {
            var me = GetCurrentUser();
            if (me == null) return NotLoggedIn();
            if (me.MustChangePassword) return MustChangePasswordFirst();

            var now = DateTime.UtcNow;
            var candidateReminders = _db.Notifications
                .AsNoTracking()
                .Where(n => n.RecipientUserId == me.Id &&
                            !n.IsRead &&
                            n.ReadAt == null &&
                            n.Type == DeadlineReminders.ClassTeacherReminder)
                .OrderBy(n => n.Id)
                .ToList();

            int markedCount = 0;
            foreach (var reminder in candidateReminders)
            {
                int claimed = _db.Database.ExecuteSql(
                    $"UPDATE notifications SET IsRead = 1, read_at = {now} WHERE Id = {reminder.Id} AND RecipientUserId = {me.Id} AND IsRead = 0 AND read_at IS NULL");
                if (claimed == 1)
                {
                    markedCount++;
                    await CreateAndPushReadReceiptAsync(reminder, me, now, ct);
                }
            }

            markedCount += _db.Database.ExecuteSql(
                $"UPDATE notifications SET IsRead = 1, read_at = {now} WHERE RecipientUserId = {me.Id} AND IsRead = 0 AND read_at IS NULL AND Type <> {DeadlineReminders.ClassTeacherReminder} AND Type <> {DeadlineReminders.Daily}");

            return Ok(new { message = markedCount + " notification(s) marked as read.", unreadCount = 0 });
        }

        // 38) POST /api/notifications/devices  -> register or reassign this device's FCM token
        [HttpPost("devices")]
        public IActionResult RegisterDevice(DeviceTokenDto dto)
        {
            var me = GetCurrentUser();
            if (me == null) return NotLoggedIn();
            if (me.MustChangePassword) return MustChangePasswordFirst();

            var token = (dto.Token ?? "").Trim();
            if (token.Length == 0)
                return Error(400, "Device token is required.");
            if (token.Length > MaxDeviceTokenLength)
                return Error(400, "Device token is too long.");
            if (token.Any(char.IsWhiteSpace) || token.Any(char.IsControl))
                return Error(400, "Device token format is invalid.");

            var platform = string.IsNullOrWhiteSpace(dto.Platform)
                ? "android"
                : dto.Platform.Trim().ToLowerInvariant();
            if (platform != "android")
                return Error(400, "Only 'android' device tokens are supported.");

            var hash = TokenHasher.Sha256Hex(token);
            var now = DateTime.UtcNow;

            var existing = _db.DeviceTokens.FirstOrDefault(d => d.TokenHash == hash);
            if (existing != null)
            {
                existing.UserId = me.Id;
                existing.Token = token;
                existing.Platform = platform;
                existing.UpdatedAt = now;
                _db.SaveChanges();
                return Ok(new { registered = true });
            }

            var added = new DeviceToken
            {
                UserId = me.Id,
                Token = token,
                TokenHash = hash,
                Platform = platform,
                UpdatedAt = now
            };
            _db.DeviceTokens.Add(added);
            try
            {
                _db.SaveChanges();
            }
            catch (DbUpdateException ex) when (ex.InnerException is MySqlException mysql && mysql.Number == 1062)
            {
                // Concurrent registration of the same token: reassign to this user.
                _db.Entry(added).State = EntityState.Detached;
                var row = _db.DeviceTokens.FirstOrDefault(d => d.TokenHash == hash);
                if (row != null)
                {
                    row.UserId = me.Id;
                    row.Token = token;
                    row.Platform = platform;
                    row.UpdatedAt = now;
                    _db.SaveChanges();
                }
            }

            return Ok(new { registered = true });
        }

        // 39) DELETE /api/notifications/devices  -> remove this device's token for the current user on logout
        [HttpDelete("devices")]
        public IActionResult UnregisterDevice([FromBody] DeviceTokenDto? dto)
        {
            var me = GetCurrentUser();
            if (me == null) return NotLoggedIn();
            if (me.MustChangePassword) return MustChangePasswordFirst();

            var token = (dto?.Token ?? "").Trim();
            if (token.Length > 0 && token.Length <= MaxDeviceTokenLength)
            {
                var hash = TokenHasher.Sha256Hex(token);
                var existing = _db.DeviceTokens.FirstOrDefault(d => d.TokenHash == hash && d.UserId == me.Id);
                if (existing != null)
                {
                    _db.DeviceTokens.Remove(existing);
                    _db.SaveChanges();
                }
            }

            return Ok(new { removed = true });
        }

        // 40) GET /api/notifications/sent  -> sender-only view of latest reminder status per assignment
        [HttpGet("sent")]
        public IActionResult GetSent([FromQuery] int? classId = null)
        {
            var me = GetCurrentUser();
            if (me == null) return NotLoggedIn();
            if (me.MustChangePassword) return MustChangePasswordFirst();
            if (me.Role != "teacher")
                return Error(403, "Only teachers can view their sent reminders.");

            var sent = _db.Notifications
                .AsNoTracking()
                .Where(n => n.SenderUserId == me.Id && n.Type == DeadlineReminders.ClassTeacherReminder)
                .Include(n => n.RecipientUser)
                .Include(n => n.Assignment)!.ThenInclude(a => a!.SchoolClass)
                .Include(n => n.Assignment)!.ThenInclude(a => a!.Subject)
                .IgnoreQueryFilters()
                .OrderByDescending(n => n.CreatedAt).ThenByDescending(n => n.Id)
                .ToList();

            if (classId != null)
            {
                sent = sent.Where(n => n.Assignment != null && n.Assignment.ClassId == classId.Value).ToList();
            }

            // Latest sent reminder per assignment
            var latestPerAssignment = sent
                .GroupBy(n => n.AssignmentId ?? -n.Id)
                .Select(g => g.First())
                .Select(n =>
                {
                    var a = n.Assignment;
                    var c = a?.SchoolClass;
                    string status;
                    if (n.ReadAt != null)
                    {
                        status = "marked_read";
                    }
                    else if (a == null || c == null || c.isDeleted ||
                             (n.RecipientUser?.isDeleted ?? false) || a.TeacherId != n.RecipientUserId)
                    {
                        status = "no_longer_relevant";
                    }
                    else if (a.SubmittedAt != null)
                    {
                        status = "marks_submitted";
                    }
                    else if (!n.IsRead)
                    {
                        status = "waiting";
                    }
                    else
                    {
                        // Cleared or legacy row with IsRead = true and ReadAt = null
                        status = "unknown";
                    }

                    return new SentReminderDto
                    {
                        NotificationId = n.Id,
                        AssignmentId = n.AssignmentId,
                        ClassId = a?.ClassId,
                        ClassName = c != null ? DtoMapper.ClassName(c) : "",
                        SubjectName = a?.Subject?.Name ?? "",
                        RecipientUserId = n.RecipientUserId,
                        RecipientName = n.RecipientUser?.FullName ?? "Teacher",
                        SentAt = n.CreatedAt,
                        ReadAt = n.ReadAt,
                        IsRead = n.IsRead,
                        Status = status
                    };
                })
                .ToList();

            return Ok(latestPerAssignment);
        }

        // 41) POST /api/notifications/run-deadline-check  -> external scheduled trigger (wakes Azure F1)
        //     Protected by X-Cron-Secret header checked in constant time; deduplicated at DB level via dedup_key.
        [AllowAnonymous]
        [HttpPost("run-deadline-check")]
        public async Task<IActionResult> RunDeadlineCheck(CancellationToken ct)
        {
            var expected = _config["Cron:DeadlineCheckSecret"];
            if (string.IsNullOrWhiteSpace(expected))
                return Error(503, "Scheduled deadline check is not configured.");

            var provided = Request.Headers["X-Cron-Secret"].FirstOrDefault();
            if (string.IsNullOrEmpty(provided) || !SecretsEqual(expected, provided))
                return Error(401, "Invalid scheduler credential.");

            var teachers = _db.Users
                .Where(u => u.Role == "teacher")
                .OrderBy(u => u.Id)
                .ToList();

            int createdCount = 0;
            int pushedCount = 0;
            int pushFailedCount = 0;

            foreach (var teacher in teachers)
            {
                var created = DeadlineReminders.CreateIfDue(_db, teacher);
                if (created == null) continue;

                createdCount++;
                var push = await SendPushAndPruneAsync(teacher.Id, created, ct);
                if (push.Outcome == FcmPushOutcome.Sent) pushedCount++;
                else if (push.Outcome == FcmPushOutcome.Failed) pushFailedCount++;
            }

            return Ok(new
            {
                evaluatedTeachers = teachers.Count,
                createdCount,
                pushedCount,
                pushFailedCount
            });
        }

        private static bool SecretsEqual(string expected, string provided)
        {
            var a = SHA256.HashData(Encoding.UTF8.GetBytes(expected));
            var b = SHA256.HashData(Encoding.UTF8.GetBytes(provided));
            return CryptographicOperations.FixedTimeEquals(a, b);
        }
    }
}
