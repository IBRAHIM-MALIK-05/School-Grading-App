using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Storage.ValueConversion;
using SchoolGradingApi.entities;

namespace SchoolGradingApi.database
{
    // The bridge between C# and MySQL.
    // Each DbSet = one table. OnModelCreating = table rules (keys, lengths, relations).
    public class AppDbContext : DbContext
    {
        public AppDbContext(DbContextOptions<AppDbContext> options)
            : base(options)
        {
        }

        public DbSet<AppUser> Users => Set<AppUser>();
        public DbSet<Subject> Subjects => Set<Subject>();
        public DbSet<SchoolClass> Classes => Set<SchoolClass>();
        public DbSet<Student> Students => Set<Student>();
        public DbSet<TeachingAssignment> TeachingAssignments => Set<TeachingAssignment>();
        public DbSet<Mark> Marks => Set<Mark>();
        public DbSet<StudentRemoval> StudentRemovals => Set<StudentRemoval>();
        public DbSet<SchoolSettings> SchoolSettings => Set<SchoolSettings>();
        public DbSet<Notification> Notifications => Set<Notification>();
        public DbSet<DeviceToken> DeviceTokens => Set<DeviceToken>();
        public DbSet<PasswordResetRequest> PasswordResetRequests => Set<PasswordResetRequest>();
        public DbSet<ArchivedResult> ArchivedResults => Set<ArchivedResult>();
        public DbSet<ArchivedResultMark> ArchivedResultMarks => Set<ArchivedResultMark>();

        // DateOnly (a date without a time, e.g. the Result Date) is saved in a MySQL DATE column.
        // Oracle's MySQL provider reads DATE values back as DateTime, so EF converts them here
        // (DateOnly <-> DateTime at midnight). Used by school_settings and notifications.
        protected override void ConfigureConventions(ModelConfigurationBuilder configurationBuilder)
        {
            configurationBuilder.Properties<DateOnly>()
                .HaveConversion<DateOnlyConverter>()
                .HaveColumnType("date");
        }

        private class DateOnlyConverter : ValueConverter<DateOnly, DateTime>
        {
            public DateOnlyConverter()
                : base(d => d.ToDateTime(TimeOnly.MinValue), dt => DateOnly.FromDateTime(dt))
            {
            }
        }

        protected override void OnModelCreating(ModelBuilder modelBuilder)
        {
            // ---------------- users ----------------
            modelBuilder.Entity<AppUser>().ToTable("users");

            modelBuilder.Entity<AppUser>()
                .Property(e => e.FullName)
                .HasMaxLength(100)
                .IsRequired();

            modelBuilder.Entity<AppUser>()
                .Property(e => e.LoginId)
                .HasMaxLength(100)
                .IsRequired();

            modelBuilder.Entity<AppUser>()
                .HasIndex(e => e.LoginId)
                .IsUnique();                      // no two users with the same Login ID

            modelBuilder.Entity<AppUser>()
                .Property(e => e.ContactEmail)
                .HasMaxLength(150);

            modelBuilder.Entity<AppUser>()
                .Property(e => e.PasswordHash)
                .HasMaxLength(100)
                .IsRequired();

            modelBuilder.Entity<AppUser>()
                .Property(e => e.Role)
                .HasMaxLength(20)
                .IsRequired();

            // Soft delete: EF adds "WHERE isDeleted = 0" to EVERY query on users by itself,
            // so a deleted user disappears from lists, pickers and login without extra code.
            // Only GetDeleted / RestoreById / HardDeleteById use .IgnoreQueryFilters() to see them.
            modelBuilder.Entity<AppUser>()
                .HasQueryFilter(e => !e.isDeleted);

            // ---------------- subjects ----------------
            modelBuilder.Entity<Subject>().ToTable("subjects");

            modelBuilder.Entity<Subject>()
                .Property(e => e.Name)
                .HasMaxLength(50)
                .IsRequired();

            modelBuilder.Entity<Subject>()
                .HasIndex(e => e.Name)
                .IsUnique();

            // ---------------- classes ----------------
            modelBuilder.Entity<SchoolClass>().ToTable("classes");

            modelBuilder.Entity<SchoolClass>()
                .Property(e => e.GradeName)
                .HasMaxLength(20)
                .IsRequired();

            modelBuilder.Entity<SchoolClass>()
                .Property(e => e.Section)
                .HasMaxLength(5)
                .IsRequired();

            modelBuilder.Entity<SchoolClass>()
                .HasIndex(e => new { e.GradeName, e.Section })
                .IsUnique();                      // only one "Class 8 - B"

            // Soft delete: deleted classes are left out of every query automatically
            // (and so are their students / subjects when loaded through the class).
            modelBuilder.Entity<SchoolClass>()
                .HasQueryFilter(e => !e.isDeleted);

            // classes.ClassTeacherId -> users.Id  (a teacher leads at most 1 class)
            modelBuilder.Entity<SchoolClass>()
                .HasOne(e => e.ClassTeacher)
                .WithMany()
                .HasForeignKey(e => e.ClassTeacherId)
                .OnDelete(DeleteBehavior.SetNull);

            modelBuilder.Entity<SchoolClass>()
                .HasIndex(e => e.ClassTeacherId)
                .IsUnique();

            // ---------------- students ----------------
            modelBuilder.Entity<Student>().ToTable("students");

            modelBuilder.Entity<Student>()
                .Property(e => e.FullName)
                .HasMaxLength(100)
                .IsRequired();

            modelBuilder.Entity<Student>()
                .Property(e => e.RollNo)
                .HasMaxLength(10)
                .IsRequired();

            // students.ClassId -> classes.Id
            modelBuilder.Entity<Student>()
                .HasOne(e => e.SchoolClass)
                .WithMany(c => c.Students)
                .HasForeignKey(e => e.ClassId)
                .OnDelete(DeleteBehavior.Restrict);

            modelBuilder.Entity<Student>()
                .HasIndex(e => new { e.ClassId, e.RollNo })
                .IsUnique();                      // roll numbers unique inside a class

            // Performance Review columns (migration AddAiReview).
            // is_demo TINYINT(1) NOT NULL DEFAULT 0: existing rows and new students are real (0)
            modelBuilder.Entity<Student>()
                .Property(e => e.IsDemo)
                .HasColumnName("is_demo")
                .HasDefaultValue(false);

            // ai_review TEXT NULL (the API saves at most Student.AiReviewMaxLength characters)
            modelBuilder.Entity<Student>()
                .Property(e => e.AiReview)
                .HasColumnName("ai_review")
                .HasColumnType("text");

            // ai_review_source VARCHAR(20) NULL: "ai" or "fallback"
            modelBuilder.Entity<Student>()
                .Property(e => e.AiReviewSource)
                .HasColumnName("ai_review_source")
                .HasMaxLength(20);

            // ai_review_updated_at DATETIME NULL (UTC)
            modelBuilder.Entity<Student>()
                .Property(e => e.AiReviewUpdatedAt)
                .HasColumnName("ai_review_updated_at")
                .HasColumnType("datetime");

            // ai_review_version INT NULL: NULL (treated as 1) for older saved reviews, 2 for current format
            modelBuilder.Entity<Student>()
                .Property(e => e.AiReviewVersion)
                .HasColumnName("ai_review_version");

            // ---------------- teaching_assignments ----------------
            modelBuilder.Entity<TeachingAssignment>().ToTable("teaching_assignments");

            modelBuilder.Entity<TeachingAssignment>()
                .HasOne(e => e.SchoolClass)
                .WithMany(c => c.Assignments)
                .HasForeignKey(e => e.ClassId)
                .OnDelete(DeleteBehavior.Restrict);

            modelBuilder.Entity<TeachingAssignment>()
                .HasOne(e => e.Subject)
                .WithMany()
                .HasForeignKey(e => e.SubjectId)
                .OnDelete(DeleteBehavior.Restrict);

            modelBuilder.Entity<TeachingAssignment>()
                .HasOne(e => e.Teacher)
                .WithMany()
                .HasForeignKey(e => e.TeacherId)
                .OnDelete(DeleteBehavior.Restrict);

            modelBuilder.Entity<TeachingAssignment>()
                .Property(e => e.MaxMarks)
                .IsRequired();

            modelBuilder.Entity<TeachingAssignment>()
                .HasIndex(e => new { e.ClassId, e.SubjectId })
                .IsUnique();                      // one teacher per subject per class

            // ---------------- marks ----------------
            modelBuilder.Entity<Mark>().ToTable("marks");

            // marks.StudentId -> students.Id  (delete student = delete their marks)
            modelBuilder.Entity<Mark>()
                .HasOne(e => e.Student)
                .WithMany(s => s.Marks)
                .HasForeignKey(e => e.StudentId)
                .OnDelete(DeleteBehavior.Cascade);

            modelBuilder.Entity<Mark>()
                .HasOne(e => e.Subject)
                .WithMany()
                .HasForeignKey(e => e.SubjectId)
                .OnDelete(DeleteBehavior.Restrict);

            modelBuilder.Entity<Mark>()
                .HasOne(e => e.EnteredBy)
                .WithMany()
                .HasForeignKey(e => e.EnteredById)
                .OnDelete(DeleteBehavior.Restrict);

            modelBuilder.Entity<Mark>()
                .HasIndex(e => new { e.StudentId, e.SubjectId })
                .IsUnique();                      // one mark per student per subject

            // ---------------- student_removals (notices for subject teachers) ----------------
            modelBuilder.Entity<StudentRemoval>().ToTable("student_removals");

            modelBuilder.Entity<StudentRemoval>()
                .Property(e => e.StudentName)
                .HasMaxLength(100)
                .IsRequired();

            modelBuilder.Entity<StudentRemoval>()
                .Property(e => e.RollNo)
                .HasMaxLength(10)
                .IsRequired();

            modelBuilder.Entity<StudentRemoval>()
                .Property(e => e.RemovedByRole)
                .HasMaxLength(20)
                .IsRequired();

            modelBuilder.Entity<StudentRemoval>()
                .HasOne(e => e.SchoolClass)
                .WithMany()
                .HasForeignKey(e => e.ClassId)
                .OnDelete(DeleteBehavior.Restrict);

            modelBuilder.Entity<StudentRemoval>()
                .HasOne(e => e.RemovedBy)
                .WithMany()
                .HasForeignKey(e => e.RemovedById)
                .OnDelete(DeleteBehavior.Restrict);

            // ---------------- school_settings (one row: Result Date + active exam name) ----------------
            modelBuilder.Entity<SchoolSettings>().ToTable("school_settings");

            modelBuilder.Entity<SchoolSettings>()
                .Property(e => e.Id)
                .ValueGeneratedNever();           // always Id = 1, never AUTO_INCREMENT

            // exam_name VARCHAR(100) NOT NULL DEFAULT 'Final Term'
            // (the default also fills in the row that already exists when the migration runs)
            modelBuilder.Entity<SchoolSettings>()
                .Property(e => e.ExamName)
                .HasColumnName("exam_name")
                .HasMaxLength(entities.SchoolSettings.ExamNameMaxLength)
                .IsRequired()
                .HasDefaultValue(entities.SchoolSettings.DefaultExamName);

            // school_settings.UpdatedByUserId -> users.Id (deleting that user keeps the date)
            modelBuilder.Entity<SchoolSettings>()
                .HasOne(e => e.UpdatedByUser)
                .WithMany()
                .HasForeignKey(e => e.UpdatedByUserId)
                .OnDelete(DeleteBehavior.SetNull);

            // ---------------- notifications (the Notification Bell) ----------------
            modelBuilder.Entity<Notification>().ToTable("notifications");

            modelBuilder.Entity<Notification>()
                .Property(e => e.Type)
                .HasMaxLength(40)
                .IsRequired();

            modelBuilder.Entity<Notification>()
                .Property(e => e.Title)
                .HasMaxLength(150)
                .IsRequired();

            modelBuilder.Entity<Notification>()
                .Property(e => e.Message)
                .HasMaxLength(1000)
                .IsRequired();

            modelBuilder.Entity<Notification>()
                .Property(e => e.IsRead)
                .HasDefaultValue(false);

            modelBuilder.Entity<Notification>()
                .Property(e => e.ReadAt)
                .HasColumnName("read_at")
                .HasColumnType("datetime");

            modelBuilder.Entity<Notification>()
                .Property(e => e.RelatedNotificationId)
                .HasColumnName("related_notification_id");

            modelBuilder.Entity<Notification>()
                .Property(e => e.DedupKey)
                .HasColumnName("dedup_key")
                .HasMaxLength(120);

            modelBuilder.Entity<Notification>()
                .HasIndex(e => e.DedupKey)
                .IsUnique();

            // notifications.RecipientUserId -> users.Id (a user removed for ever loses their inbox)
            modelBuilder.Entity<Notification>()
                .HasOne(e => e.RecipientUser)
                .WithMany()
                .HasForeignKey(e => e.RecipientUserId)
                .OnDelete(DeleteBehavior.Cascade);

            // notifications.SenderUserId -> users.Id (null = automatic system reminder)
            modelBuilder.Entity<Notification>()
                .HasOne(e => e.SenderUser)
                .WithMany()
                .HasForeignKey(e => e.SenderUserId)
                .OnDelete(DeleteBehavior.SetNull);

            // notifications.AssignmentId -> teaching_assignments.Id (which subject + class)
            modelBuilder.Entity<Notification>()
                .HasOne(e => e.Assignment)
                .WithMany()
                .HasForeignKey(e => e.AssignmentId)
                .OnDelete(DeleteBehavior.SetNull);

            // notifications.RelatedNotificationId -> notifications.Id (read receipt -> reminder)
            modelBuilder.Entity<Notification>()
                .HasOne(e => e.RelatedNotification)
                .WithMany()
                .HasForeignKey(e => e.RelatedNotificationId)
                .OnDelete(DeleteBehavior.SetNull);

            // Fast "do I already have today's reminder of this type?" check (deduplication)
            modelBuilder.Entity<Notification>()
                .HasIndex(e => new { e.RecipientUserId, e.NotificationDate, e.Type });

            // ---------------- device_tokens (FCM Android registration tokens) ----------------
            modelBuilder.Entity<DeviceToken>().ToTable("device_tokens");

            modelBuilder.Entity<DeviceToken>()
                .Property(e => e.Token)
                .HasColumnName("token")
                .HasColumnType("text")
                .IsRequired();

            modelBuilder.Entity<DeviceToken>()
                .Property(e => e.TokenHash)
                .HasColumnName("token_hash")
                .HasMaxLength(64)
                .IsRequired();

            modelBuilder.Entity<DeviceToken>()
                .HasIndex(e => e.TokenHash)
                .IsUnique();

            modelBuilder.Entity<DeviceToken>()
                .Property(e => e.Platform)
                .HasColumnName("platform")
                .HasMaxLength(20)
                .IsRequired();

            modelBuilder.Entity<DeviceToken>()
                .Property(e => e.UpdatedAt)
                .HasColumnName("updated_at")
                .HasColumnType("datetime");

            modelBuilder.Entity<DeviceToken>()
                .HasOne(e => e.User)
                .WithMany()
                .HasForeignKey(e => e.UserId)
                .OnDelete(DeleteBehavior.Cascade);

            modelBuilder.Entity<DeviceToken>()
                .HasIndex(e => e.UserId);

            // ---------------- password_reset_requests ----------------
            modelBuilder.Entity<PasswordResetRequest>().ToTable("password_reset_requests");

            modelBuilder.Entity<PasswordResetRequest>()
                .Property(e => e.Status)
                .HasColumnName("status")
                .HasMaxLength(20)
                .IsRequired();

            modelBuilder.Entity<PasswordResetRequest>()
                .Property(e => e.PendingKey)
                .HasColumnName("pending_key")
                .HasMaxLength(40);

            modelBuilder.Entity<PasswordResetRequest>()
                .HasIndex(e => e.PendingKey)
                .IsUnique();

            modelBuilder.Entity<PasswordResetRequest>()
                .Property(e => e.RequestedAt)
                .HasColumnName("requested_at")
                .HasColumnType("datetime");

            modelBuilder.Entity<PasswordResetRequest>()
                .Property(e => e.HandledAt)
                .HasColumnName("handled_at")
                .HasColumnType("datetime");

            modelBuilder.Entity<PasswordResetRequest>()
                .Property(e => e.HandledByAdminId)
                .HasColumnName("handled_by_admin_id");

            modelBuilder.Entity<PasswordResetRequest>()
                .HasOne(e => e.User)
                .WithMany()
                .HasForeignKey(e => e.UserId)
                .OnDelete(DeleteBehavior.Cascade);

            modelBuilder.Entity<PasswordResetRequest>()
                .HasOne(e => e.HandledByAdmin)
                .WithMany()
                .HasForeignKey(e => e.HandledByAdminId)
                .OnDelete(DeleteBehavior.SetNull);

            modelBuilder.Entity<PasswordResetRequest>()
                .HasIndex(e => new { e.Status, e.RequestedAt });

            modelBuilder.Entity<PasswordResetRequest>()
                .HasIndex(e => new { e.UserId, e.RequestedAt });

            // ---------------- archived_results (previous exam term snapshots) ----------------
            modelBuilder.Entity<ArchivedResult>().ToTable("archived_results");

            modelBuilder.Entity<ArchivedResult>()
                .Property(e => e.ExamName)
                .HasMaxLength(entities.SchoolSettings.ExamNameMaxLength)
                .IsRequired();

            modelBuilder.Entity<ArchivedResult>()
                .Property(e => e.ArchivedAt)
                .HasColumnType("datetime");

            modelBuilder.Entity<ArchivedResult>()
                .Property(e => e.ClassName)
                .HasMaxLength(60)
                .IsRequired();

            modelBuilder.Entity<ArchivedResult>()
                .Property(e => e.StudentName)
                .HasMaxLength(100)
                .IsRequired();

            modelBuilder.Entity<ArchivedResult>()
                .Property(e => e.RollNo)
                .HasMaxLength(10)
                .IsRequired();

            modelBuilder.Entity<ArchivedResult>()
                .Property(e => e.ClassTeacherName)
                .HasMaxLength(100);

            modelBuilder.Entity<ArchivedResult>()
                .Property(e => e.Grade)
                .HasMaxLength(5)
                .IsRequired();

            modelBuilder.Entity<ArchivedResult>()
                .Property(e => e.Remarks)
                .HasMaxLength(Student.AiReviewMaxLength);

            modelBuilder.Entity<ArchivedResult>()
                .HasIndex(e => new { e.ArchivedYear, e.ArchivedMonth, e.ExamName, e.ClassName, e.RollNo })
                .IsUnique();

            modelBuilder.Entity<ArchivedResult>()
                .HasIndex(e => new { e.ArchivedYear, e.ArchivedMonth });

            modelBuilder.Entity<ArchivedResultMark>().ToTable("archived_result_marks");

            modelBuilder.Entity<ArchivedResultMark>()
                .Property(e => e.SubjectName)
                .HasMaxLength(60)
                .IsRequired();

            modelBuilder.Entity<ArchivedResultMark>()
                .HasOne(e => e.ArchivedResult)
                .WithMany(r => r.Marks)
                .HasForeignKey(e => e.ArchivedResultId)
                .OnDelete(DeleteBehavior.Cascade);

            // ---------------- demo data ----------------
            SeedData.Add(modelBuilder);
        }
    }
}
