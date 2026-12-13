using System.Text.RegularExpressions;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using SchoolGradingApi.database;
using SchoolGradingApi.Dtos;
using SchoolGradingApi.entities;
using SchoolGradingApi.helpers;

namespace SchoolGradingApi.Controllers
{
    [Route("api/auth")]
    public class AuthController : AppControllerBase
    {
        private readonly IConfiguration _config;
        private readonly PasswordResetRateLimiter _resetRateLimiter;

        private const string GenericResetRequestMessage =
            "If this account exists, your request has been sent to the school Admin.";

        public AuthController(
            AppDbContext db,
            IConfiguration config,
            PasswordResetRateLimiter resetRateLimiter) : base(db)
        {
            _config = config;
            _resetRateLimiter = resetRateLimiter;
        }

        // 1) POST /api/auth/login  -> checks the password and returns a JWT token
        [AllowAnonymous]
        [HttpPost("login")]
        public IActionResult Login(LoginDto dto)
        {
            var loginId = dto.LoginId.Trim().ToLower();
            var user = _db.Users.FirstOrDefault(u => u.LoginId == loginId);

            // Same message for "no such user" and "wrong password" (safer)
            if (user == null || !PasswordHelper.Verify(dto.Password, user.PasswordHash))
            {
                return Error(401, "Invalid Login ID or password.");
            }

            // Admin Login vs Teacher / VP Login (only when the app says which screen was used).
            // Checked AFTER the password, so it never reveals the role of an account to a stranger.
            var portal = dto.Portal?.Trim().ToLower();
            if (portal == "admin" && user.Role != "admin")
                return Error(403, "This dashboard is for Admins only. Please use the Staff app.");
            if (portal == "staff" && user.Role == "admin")
                return Error(403, "This is an Admin account. Please use the Admin Dashboard.");
            if (portal != null && portal != "admin" && portal != "staff")
                return Error(400, "Portal must be \"admin\" or \"staff\".");

            var (token, expiresAt) = JwtHelper.CreateToken(user, _config);
            return Ok(new LoginResponseDto
            {
                Token = token,
                ExpiresAt = expiresAt,
                User = MakeUserDto(user)
            });
        }

        // 2) POST /api/auth/change-password  -> also used for the forced first-login change
        [HttpPost("change-password")]
        public IActionResult ChangePassword(ChangePasswordDto dto)
        {
            var me = GetCurrentUser();
            if (me == null) return NotLoggedIn();
            // (no MustChangePassword check here: this is how they fix it)

            if (!PasswordHelper.Verify(dto.CurrentPassword, me.PasswordHash))
            {
                return Error(400, "Current password is incorrect.");
            }

            var problem = PasswordHelper.CheckNewPassword(me, dto.CurrentPassword, dto.NewPassword);
            if (problem != null)
            {
                return Error(400, problem);
            }

            me.PasswordHash = PasswordHelper.Hash(dto.NewPassword);
            me.MustChangePassword = false;
            _db.SaveChanges();

            return Ok(MakeUserDto(me));
        }

        // 3) POST /api/auth/register  -> Admin creates a Teacher or Principal/VP account
        [HttpPost("register")]
        public IActionResult Register(AddUserDto dto)
        {
            var me = GetCurrentUser();
            if (me == null) return NotLoggedIn();
            if (me.MustChangePassword) return MustChangePasswordFirst();
            if (me.Role != "admin") return Error(403, "Only the Admin can create accounts.");

            // ----- check the input -----
            var fullName = (dto.FullName ?? "").Trim();
            var email = (dto.ContactEmail ?? "").Trim();
            var pairs = dto.Assignments ?? new List<SubjectClassDto>();
            var nameProblem = CheckNameAndEmail(fullName, email);
            if (nameProblem != null) return nameProblem;
            if (dto.Role != "teacher" && dto.Role != "vp")
                return Error(400, "Role must be 'teacher' or 'vp'.");
            if (dto.Role != "teacher" && (dto.ClassTeacherOfClassId != null || dto.AssignmentIds.Count > 0 || pairs.Count > 0))
                return Error(400, "Only a Teacher can be a Class Teacher or teach subjects.");
            var pairProblem = CheckSubjectClassPairs(pairs);
            if (pairProblem != null) return pairProblem;

            SchoolClass? classToLead = null;
            if (dto.ClassTeacherOfClassId != null)
            {
                classToLead = _db.Classes.FirstOrDefault(c => c.Id == dto.ClassTeacherOfClassId);
                if (classToLead == null)
                    return Error(404, "Class not found.");
                if (classToLead.ClassTeacherId != null)
                    return Error(409, DtoMapper.ClassName(classToLead) + " already has a Class Teacher.");
            }

            var assignments = _db.TeachingAssignments.Where(a => dto.AssignmentIds.Contains(a.Id)).ToList();
            if (assignments.Count != dto.AssignmentIds.Distinct().Count())
                return Error(400, "One or more selected subjects do not exist.");

            // ----- create the user -----
            // One transaction: if giving the class / subjects fails, the new user is rolled back too
            // (no half-created account without its duties).
            using var transaction = _db.Database.BeginTransaction();
            // IgnoreQueryFilters: soft-deleted users still own their Login ID (UNIQUE in MySQL)
            var existingLoginIds = _db.Users.IgnoreQueryFilters().Select(u => u.LoginId).ToList();
            var temporaryPassword = PasswordHelper.GenerateTemporaryPassword();

            var user = new AppUser
            {
                FullName = fullName,
                LoginId = PasswordHelper.GenerateLoginId(fullName, existingLoginIds),
                ContactEmail = email,
                PasswordHash = PasswordHelper.Hash(temporaryPassword),
                Role = dto.Role,
                MustChangePassword = true,          // must change at first login
                CreatedAt = DateTime.UtcNow
            };
            _db.Users.Add(user);
            // now user.Id exists. (Not saved = the same Login ID was created at this moment:
            // returning here rolls the transaction back, so nothing is half-created.)
            if (!TrySaveChanges()) return SavedAtTheSameTime();

            // Make them class teacher + give them their subjects (replaces the old teacher)
            if (classToLead != null)
            {
                classToLead.ClassTeacherId = user.Id;
            }
            foreach (var assignment in assignments)
            {
                assignment.TeacherId = user.Id;
            }
            // A subject that is new in a class changes its result cards: clear their Performance Reviews
            AiReviewCache.LockClassesAndInvalidate(_db, ClassesGettingNewSubjects(pairs));
            GiveSubjectClasses(user.Id, pairs);    // "Mathematics -> Class 8 - A" picks
            if (!TrySaveChanges()) return SavedAtTheSameTime();   // not committed = the new user is rolled back too
            transaction.Commit();                   // both saves succeed together (or neither)

            // 201 Created + the details the Admin will share (shown only once)
            return StatusCode(201, new CredentialsDto
            {
                FullName = user.FullName,
                LoginId = user.LoginId,
                TemporaryPassword = temporaryPassword,
                ContactEmail = user.ContactEmail
            });
        }

        // 4) POST /api/auth/reset-password/{userId}  -> Admin resets a forgotten password
        [HttpPost("reset-password/{userId}")]
        public async Task<IActionResult> ResetPassword(int userId)
        {
            var me = GetCurrentUser();
            if (me == null) return NotLoggedIn();
            if (me.MustChangePassword) return MustChangePasswordFirst();
            if (me.Role != "admin") return Error(403, "Only the Admin can reset passwords.");

            ResolvePasswordResetDto? dto = null;
            if (Request.HasJsonContentType())
            {
                try
                {
                    dto = await Request.ReadFromJsonAsync<ResolvePasswordResetDto>();
                }
                catch (System.Text.Json.JsonException)
                {
                    return Error(400, "Invalid request body.");
                }
            }
            if (dto == null || !dto.VerifiedIdentity)
                return Error(400, "Confirm that you verified this person through school records or in person before resetting their password.");

            var user = _db.Users.FirstOrDefault(u => u.Id == userId);
            if (user == null) return Error(404, "User not found.");
            if (user.Id == me.Id) return Error(400, "Use Change Password for your own account.");

            using var transaction = _db.Database.BeginTransaction(System.Data.IsolationLevel.ReadCommitted);
            var credentials = IssueTemporaryPassword(user);
            var now = DateTime.UtcNow;
            _db.Database.ExecuteSqlInterpolated(
                $"UPDATE password_reset_requests SET status = 'resolved', pending_key = NULL, handled_at = {now}, handled_by_admin_id = {me.Id} WHERE UserId = {user.Id} AND status = 'pending'");
            transaction.Commit();

            return Ok(credentials);
        }

        // 5) POST /api/auth/password-reset-requests  -> Staff asks Admin to reset their password
        [AllowAnonymous]
        [HttpPost("password-reset-requests")]
        public IActionResult RequestPasswordReset(RequestPasswordResetDto dto)
        {
            var loginId = (dto.LoginId ?? "").Trim().ToLowerInvariant();
            if (string.IsNullOrWhiteSpace(loginId) || loginId.Length > 100)
                return Error(400, "Please enter your Login ID.");

            var ipKey = HttpContext.Connection.RemoteIpAddress?.ToString() ?? "local";
            if (!_resetRateLimiter.TryConsume(ipKey, loginId))
                return Error(429, "Too many password reset requests. Please wait a few minutes and try again.");

            // Never reveal whether the account exists, is deleted, is Admin, or already has a request.
            var user = _db.Users.FirstOrDefault(u => u.LoginId == loginId && u.Role != "admin");
            if (user != null)
            {
                var alreadyPending = _db.PasswordResetRequests
                    .Any(r => r.UserId == user.Id && r.Status == "pending");
                if (!alreadyPending)
                {
                    _db.PasswordResetRequests.Add(new PasswordResetRequest
                    {
                        UserId = user.Id,
                        Status = "pending",
                        PendingKey = $"user:{user.Id}",
                        RequestedAt = DateTime.UtcNow
                    });
                    TrySaveChanges(); // ignores 1062 duplicate pending_key if two submits race
                }
            }

            return Ok(new { message = GenericResetRequestMessage });
        }

        // 6) GET /api/auth/password-reset-requests  -> Admin sees pending reset requests
        [HttpGet("password-reset-requests")]
        public IActionResult GetPasswordResetRequests()
        {
            var me = GetCurrentUser();
            if (me == null) return NotLoggedIn();
            if (me.MustChangePassword) return MustChangePasswordFirst();
            if (me.Role != "admin") return Error(403, "Only the Admin can view password reset requests.");

            var classByTeacher = _db.Classes
                .Where(c => c.ClassTeacherId != null)
                .ToList()
                .ToDictionary(c => c.ClassTeacherId!.Value, c => DtoMapper.ClassName(c));

            var rows = (from r in _db.PasswordResetRequests
                        join u in _db.Users on r.UserId equals u.Id
                        where r.Status == "pending" && u.Role != "admin"
                        orderby r.RequestedAt descending, r.Id descending
                        select new { r.Id, r.UserId, u.FullName, u.LoginId, u.Role, u.ContactEmail, r.RequestedAt, r.Status })
                .ToList();

            var result = rows.Select(row => new PasswordResetRequestDto
            {
                Id = row.Id,
                UserId = row.UserId,
                FullName = row.FullName,
                LoginId = row.LoginId,
                Role = row.Role,
                ClassTeacherOfClassName = classByTeacher.TryGetValue(row.UserId, out var className) ? className : null,
                ContactEmail = row.ContactEmail,
                RequestedAt = row.RequestedAt,
                Status = row.Status
            }).ToList();

            return Ok(result);
        }

        // 7) POST /api/auth/password-reset-requests/{id}/reject  -> Admin rejects without resetting
        [HttpPost("password-reset-requests/{id:int}/reject")]
        public IActionResult RejectPasswordResetRequest(int id)
        {
            var me = GetCurrentUser();
            if (me == null) return NotLoggedIn();
            if (me.MustChangePassword) return MustChangePasswordFirst();
            if (me.Role != "admin") return Error(403, "Only the Admin can manage password reset requests.");

            var now = DateTime.UtcNow;
            var claimed = _db.Database.ExecuteSqlInterpolated(
                $"UPDATE password_reset_requests SET status = 'rejected', pending_key = NULL, handled_at = {now}, handled_by_admin_id = {me.Id} WHERE Id = {id} AND status = 'pending'");
            if (claimed == 0)
            {
                return _db.PasswordResetRequests.Any(r => r.Id == id)
                    ? Error(409, "This password reset request has already been handled.")
                    : Error(404, "Password reset request not found.");
            }

            return Ok(new { message = "Password reset request rejected." });
        }

        // 8) POST /api/auth/password-reset-requests/{id}/reset  -> Verified Admin resets password
        [HttpPost("password-reset-requests/{id:int}/reset")]
        public IActionResult ResolvePasswordResetRequest(int id, ResolvePasswordResetDto dto)
        {
            var me = GetCurrentUser();
            if (me == null) return NotLoggedIn();
            if (me.MustChangePassword) return MustChangePasswordFirst();
            if (me.Role != "admin") return Error(403, "Only the Admin can reset passwords.");

            if (dto == null || !dto.VerifiedIdentity)
                return Error(400, "Confirm that you verified this person through school records or in person before resetting their password.");

            using var transaction = _db.Database.BeginTransaction(System.Data.IsolationLevel.ReadCommitted);
            var now = DateTime.UtcNow;
            var claimed = _db.Database.ExecuteSqlInterpolated(
                $"UPDATE password_reset_requests SET status = 'resolved', pending_key = NULL, handled_at = {now}, handled_by_admin_id = {me.Id} WHERE Id = {id} AND status = 'pending'");
            if (claimed == 0)
            {
                transaction.Rollback();
                return _db.PasswordResetRequests.Any(r => r.Id == id)
                    ? Error(409, "This password reset request has already been handled.")
                    : Error(404, "Password reset request not found.");
            }

            var req = _db.PasswordResetRequests.AsNoTracking().First(r => r.Id == id);
            var user = _db.Users.FirstOrDefault(u => u.Id == req.UserId);
            if (user == null)
            {
                transaction.Rollback();
                return Error(404, "User not found.");
            }
            if (user.Id == me.Id || user.Role == "admin")
            {
                transaction.Rollback();
                return Error(400, "Use Change Password for your own account.");
            }

            var credentials = IssueTemporaryPassword(user);
            transaction.Commit();
            return Ok(credentials);
        }

        private CredentialsDto IssueTemporaryPassword(AppUser user)
        {
            var temporaryPassword = PasswordHelper.GenerateTemporaryPassword();
            user.PasswordHash = PasswordHelper.Hash(temporaryPassword);
            user.MustChangePassword = true;
            _db.SaveChanges();

            return new CredentialsDto
            {
                FullName = user.FullName,
                LoginId = user.LoginId,
                TemporaryPassword = temporaryPassword,
                ContactEmail = user.ContactEmail
            };
        }
    }
}
