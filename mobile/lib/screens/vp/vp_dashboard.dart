// lib/screens/vp/vp_dashboard.dart
// Principal / VP: school-wide overview with real counts
// and the status of every class.

import 'package:material_ui/material_ui.dart';

import '../../models/school_class.dart';
import '../../services/current_service.dart';
import '../../services/push_service.dart';
import '../../widgets/app_drawer.dart';
import '../../widgets/app_theme.dart';
import '../../widgets/async_views.dart';
import '../../widgets/status_chip.dart';
import '../shared/class_tracker_screen.dart';
import 'result_date_card.dart';

class VpDashboard extends StatefulWidget {
  const VpDashboard({super.key});

  @override
  State<VpDashboard> createState() => _VpDashboardState();
}

class _VpDashboardState extends State<VpDashboard> {
  late Future<SchoolOverview> _future;

  @override
  void initState() {
    super.initState();
    _future = dataService.getOverview();
    pushService.clearPendingNotificationId();
    pushService.syncForCurrentUser();
  }

  Future<void> _reload() async {
    setState(() {
      _future = dataService.getOverview();
    });
    await _future;
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final compactTitle = width < 360 || (width / textScale) < 285;
    return Scaffold(
      appBar: AppBar(
        title: Text(compactTitle ? 'VP Overview' : 'Principal / VP Overview'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
            onPressed: _reload,
          ),
        ],
      ),
      drawer: AppDrawer(onReturn: _reload),
      body: FutureBuilder<SchoolOverview>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const LoadingView(message: 'Loading school overview...');
          }
          if (snapshot.hasError) {
            return ErrorView(error: snapshot.error!, onRetry: _reload);
          }
          final overview = snapshot.data!;

          return RefreshIndicator(
            onRefresh: _reload,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Welcome, ${dataService.currentUser!.fullName}',
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                const ResultDateCard(), // only the VP can set / change / clear it
                const SizedBox(height: 12),
                // 4 stat tiles (2 x 2)
                Row(
                  children: [
                    _statTile('Sections', overview.sections, Icons.class_outlined, semantic),
                    _statTile('Students', overview.students, Icons.school_outlined, semantic),
                  ],
                ),
                Row(
                  children: [
                    _statTile('Teachers', overview.teachers, Icons.co_present_outlined, semantic),
                    _statTile('Cards Ready', overview.cardsReady, Icons.task_alt, semantic),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '${overview.pendingSubjects} subject submissions pending',
                  style: TextStyle(color: semantic.muted),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Class Grading Status',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                if (overview.classes.isEmpty)
                  const EmptyView(message: 'No classes have been created yet.'),
                for (final c in overview.classes) _classCard(c),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _statTile(String label, int value, IconData icon, AppSemanticColors semantic) {
    return Expanded(
      child: Card(
        margin: const EdgeInsets.all(4),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: semantic.accent, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '$value',
                      style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(color: semantic.muted, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _classCard(SchoolClass c) {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.class_outlined),
        title: Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600)),
            StatusChip.classStatus(c.statusLabel),
          ],
        ),
        subtitle: Text(
          '${c.submittedCount}/${c.subjects.length} subjects submitted • ${c.studentCount} students\n'
          'Class Teacher: ${c.classTeacherName ?? 'not assigned'}',
        ),
        isThreeLine: true,
        trailing: const Icon(Icons.chevron_right),
        onTap: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ClassTrackerScreen(classId: c.id, isClassTeacher: false),
            ),
          );
          _reload();
        },
      ),
    );
  }
}
