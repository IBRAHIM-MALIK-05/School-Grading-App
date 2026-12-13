using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using Xunit;

namespace SchoolGradingApi.Tests
{
    public class ArchivedResultsTests
    {
        public ArchivedResultsTests()
        {
            TestDatabase.Reset();
        }

        [Fact]
        public async Task Migration_seeds_Assessment_1_and_endpoints_enforce_roles_and_return_detail()
        {
            await using var api = new ApiFactory();
            var admin = await api.LoginAs(Seed.Admin);
            var vp = await api.LoginAs(Seed.Vp);
            var teacher = await api.LoginAs(Seed.Maryam);

            // Subject teacher is blocked (403)
            var teacherList = await teacher.GetAsync("/api/archived-results");
            Assert.Equal(HttpStatusCode.Forbidden, teacherList.StatusCode);

            // Admin & VP see seeded Assessment 1 archive
            var vpList = await vp.GetAsync("/api/archived-results");
            Assert.Equal(HttpStatusCode.OK, vpList.StatusCode);

            var listResp = await admin.GetAsync("/api/archived-results?examName=Assessment+1");
            Assert.Equal(HttpStatusCode.OK, listResp.StatusCode);
            var json = await listResp.Json();
            var exams = json.GetProperty("exams").EnumerateArray().Select(e => e.GetString()).ToList();
            Assert.Contains("Assessment 1", exams);

            var results = json.GetProperty("results").EnumerateArray().ToList();
            Assert.Equal(8, results.Count);

            var saad = results.Single(r => r.GetProperty("studentName").GetString() == "Saad");
            Assert.Equal("Class 9 - A", saad.GetProperty("className").GetString());
            Assert.Equal(258, saad.GetProperty("totalObtained").GetInt32());
            Assert.Equal(380, saad.GetProperty("totalMax").GetInt32());
            Assert.Equal("B", saad.GetProperty("grade").GetString());

            // Fetch detail card for Saad
            int saadArchiveId = saad.GetProperty("id").GetInt32();
            var detailResp = await admin.GetAsync($"/api/archived-results/{saadArchiveId}");
            Assert.Equal(HttpStatusCode.OK, detailResp.StatusCode);
            var detail = await detailResp.Json();
            Assert.Equal(5, detail.GetProperty("marks").GetArrayLength());
            Assert.Contains("Saad excelled in Biology", detail.GetProperty("remarks").GetString());
        }

        [Fact]
        public async Task Publishing_a_class_auto_archives_results_and_manual_snapshot_archives_custom_exam()
        {
            await using var api = new ApiFactory();
            var admin = await api.LoginAs(Seed.Admin);
            var maryam = await api.LoginAs(Seed.Maryam); // Class Teacher of 9-A (complete Final Term marks)
            var sania = await api.LoginAs(Seed.Sania);

            // Teachers cannot call snapshot
            Assert.Equal(HttpStatusCode.Forbidden, (await sania.PostAsJsonAsync("/api/archived-results/snapshot", new { classId = Seed.Class9A })).StatusCode);

            // Incomplete class (8-B has pending Physics/Chemistry marks for roll 02..05) is rejected (409)
            Assert.Equal(HttpStatusCode.Conflict, (await admin.PostAsJsonAsync("/api/archived-results/snapshot", new { classId = Seed.Class8B, examName = "Assessment 2" })).StatusCode);

            // Publishing Class 9-A automatically snapshots active exam ("Final Term") to archived_results
            var pubResp = await maryam.PutAsJsonAsync($"/api/classes/{Seed.Class9A}/publish", new { publish = true });
            Assert.Equal(HttpStatusCode.OK, pubResp.StatusCode);

            var finalList = await (await admin.GetAsync("/api/archived-results?examName=Final+Term")).Json();
            var finalResults = finalList.GetProperty("results").EnumerateArray().ToList();
            Assert.Equal(5, finalResults.Count);

            // Assessment 1 remains completely untouched in history!
            var a1List = await (await admin.GetAsync("/api/archived-results?examName=Assessment+1")).Json();
            Assert.Equal(8, a1List.GetProperty("results").GetArrayLength());

            // Admin can also manually snapshot completed Class 9-A under "Assessment 2"
            var snapResp = await admin.PostAsJsonAsync("/api/archived-results/snapshot", new { classId = Seed.Class9A, examName = "Assessment 2" });
            Assert.Equal(HttpStatusCode.OK, snapResp.StatusCode);
            var snapJson = await snapResp.Json();
            Assert.Equal(5, snapJson.GetProperty("archivedCount").GetInt32());

            var a2List = await (await admin.GetAsync("/api/archived-results?examName=Assessment+2&className=Class+9+-+A")).Json();
            Assert.Equal(5, a2List.GetProperty("results").GetArrayLength());
        }
    }
}
