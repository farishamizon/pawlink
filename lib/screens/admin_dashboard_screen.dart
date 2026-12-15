import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/pawlink_style.dart';

const _green = PawLinkStyle.midnight;
const _greenTint = PawLinkStyle.mist;
const _border = PawLinkStyle.outline;

Card _panel({required Widget child}) => Card(
  color: PawLinkStyle.card,
  elevation: 0,
  margin: EdgeInsets.zero,
  clipBehavior: Clip.antiAlias,
  shape: RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(16),
    side: const BorderSide(color: _border),
  ),
  child: child,
);

class _StatusPanel extends StatelessWidget {
  const _StatusPanel({
    required this.title,
    required this.description,
    this.icon,
    this.action,
  });

  final String title;
  final String description;
  final IconData? icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _panel(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (icon case final statusIcon?)
              Icon(statusIcon, color: _green, size: 28)
            else
              const LinearProgressIndicator(),
            const SizedBox(height: 14),
            Text(title, style: theme.textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(description, style: theme.textTheme.bodyMedium),
            if (action case final button?) ...[
              const SizedBox(height: 16),
              button,
            ],
          ],
        ),
      ),
    );
  }
}

enum _Section {
  overview('Overview', Icons.dashboard_outlined),
  users('Users', Icons.people_outline),
  pets('Pets', Icons.pets),
  lostPets('Lost Pets', Icons.location_searching),
  securityLogs('Security Logs', Icons.shield_outlined);

  const _Section(this.label, this.icon);
  final String label;
  final IconData icon;
}

class AdminDashboardScreen extends StatelessWidget {
  const AdminDashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(context).copyWith(
        colorScheme: PawLinkStyle.colors,
        scaffoldBackgroundColor: PawLinkStyle.ivory,
        inputDecorationTheme: InputDecorationTheme(
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
      child: StreamBuilder<User?>(
        stream: FirebaseAuth.instance.authStateChanges(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Scaffold(
              body: Padding(
                padding: EdgeInsets.all(24),
                child: _StatusPanel(
                  icon: Icons.error_outline,
                  title: 'Unable to check your session',
                  description: 'Refresh the page to try again.',
                ),
              ),
            );
          }
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Scaffold(
              body: Padding(
                padding: EdgeInsets.all(24),
                child: _StatusPanel(
                  title: 'Checking your session',
                  description: 'Connecting to PawLink.',
                ),
              ),
            );
          }
          final user = snapshot.data;
          return user == null
              ? const _AdminLogin()
              : _Dashboard(key: ValueKey(user.uid));
        },
      ),
    );
  }
}

class _AdminLogin extends StatefulWidget {
  const _AdminLogin();

  @override
  State<_AdminLogin> createState() => _AdminLoginState();
}

class _AdminLoginState extends State<_AdminLogin> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: _email.text.trim(),
        password: _password.text,
      );
    } on FirebaseAuthException {
      if (mounted) {
        setState(
          () => _error =
              'Unable to sign in. Check your credentials and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: _panel(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: CircleAvatar(
                        radius: 24,
                        backgroundColor: _greenTint,
                        foregroundColor: _green,
                        child: Icon(Icons.pets),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'PawLink Admin',
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    const Text('Sign in with your administrator account.'),
                    const SizedBox(height: 24),
                    TextField(
                      controller: _email,
                      enabled: !_busy,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(labelText: 'Email'),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _password,
                      enabled: !_busy,
                      obscureText: true,
                      decoration: const InputDecoration(labelText: 'Password'),
                      onSubmitted: (_) => _signIn(),
                    ),
                    const SizedBox(height: 20),
                    if (_error case final message?) ...[
                      Text(
                        message,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    FilledButton(
                      onPressed: _busy ? null : _signIn,
                      style: FilledButton.styleFrom(
                        backgroundColor: _green,
                        minimumSize: const Size.fromHeight(48),
                      ),
                      child: Text(_busy ? 'Signing in…' : 'Sign in'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Dashboard extends StatefulWidget {
  const _Dashboard({super.key});

  @override
  State<_Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<_Dashboard> {
  final _functions = FirebaseFunctions.instanceFor(region: 'asia-southeast1');
  final _tableScroll = ScrollController();
  _Section _section = _Section.overview;
  String? _cursor;
  late Future<Map<String, dynamic>> _page = _fetch();

  @override
  void dispose() {
    _tableScroll.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> _fetch() async {
    final overview = _section == _Section.overview;
    final result = await _functions
        .httpsCallable(overview ? 'adminOverview' : 'adminListRecords')
        .call<Map<String, dynamic>>({
          if (!overview) 'section': _section.name,
          if (_cursor != null) 'cursor': _cursor,
        });
    return result.data;
  }

  void _load(_Section section, [String? cursor]) {
    setState(() {
      _section = section;
      _cursor = cursor;
      _page = _fetch();
    });
  }

  Future<void> _logout() async {
    try {
      await FirebaseAuth.instance.signOut();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to sign out. Please try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: _green,
        foregroundColor: Colors.white,
        title: const Text('PawLink Admin'),
        actions: [
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            onPressed: _logout,
            icon: const Icon(Icons.logout),
            label: const Text('Logout'),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _page,
        builder: (context, snapshot) {
          final error = snapshot.error;
          if (error is FirebaseFunctionsException &&
              (error.code == 'permission-denied' ||
                  error.code == 'unauthenticated')) {
            return Padding(
              padding: const EdgeInsets.all(24),
              child: Align(
                alignment: Alignment.topLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: _StatusPanel(
                    icon: Icons.lock_outline,
                    title: 'Administrator access required',
                    description:
                        'Sign out and use an authorized administrator account.',
                    action: OutlinedButton(
                      onPressed: _logout,
                      child: const Text('Sign out'),
                    ),
                  ),
                ),
              ),
            );
          }
          return LayoutBuilder(
            builder: (context, constraints) {
              final desktop = constraints.maxWidth >= 850;
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (desktop)
                    NavigationRail(
                      extended: true,
                      minExtendedWidth: 220,
                      groupAlignment: -1,
                      backgroundColor: PawLinkStyle.card,
                      indicatorColor: PawLinkStyle.butter,
                      selectedIconTheme: const IconThemeData(color: _green),
                      selectedLabelTextStyle: const TextStyle(
                        color: _green,
                        fontWeight: FontWeight.w700,
                      ),
                      leading: const Padding(
                        padding: EdgeInsets.fromLTRB(16, 20, 12, 14),
                        child: Text(
                          'Workspace',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      selectedIndex: _section.index,
                      onDestinationSelected: (index) =>
                          _load(_Section.values[index]),
                      destinations: [
                        for (final section in _Section.values)
                          NavigationRailDestination(
                            icon: Icon(section.icon),
                            label: Text(section.label),
                          ),
                      ],
                    ),
                  if (desktop) const VerticalDivider(width: 1, color: _border),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.all(desktop ? 28 : 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (!desktop)
                            DropdownButton<_Section>(
                              value: _section,
                              onChanged: (value) {
                                if (value != null) _load(value);
                              },
                              items: [
                                for (final section in _Section.values)
                                  DropdownMenuItem(
                                    value: section,
                                    child: Text(section.label),
                                  ),
                              ],
                            ),
                          Text(
                            _section.label,
                            style: Theme.of(context).textTheme.headlineMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 16),
                          if (snapshot.connectionState != ConnectionState.done)
                            _StatusPanel(
                              title: 'Loading ${_section.label}',
                              description: 'Fetching the latest records.',
                            )
                          else if (snapshot.hasError)
                            _StatusPanel(
                              icon: Icons.error_outline,
                              title: 'Unable to load this section',
                              description: 'Reload to try again.',
                              action: OutlinedButton(
                                onPressed: () => _load(_section),
                                child: const Text('Reload'),
                              ),
                            )
                          else if (_section == _Section.overview)
                            _summary(snapshot.data!)
                          else
                            _table(snapshot.data!),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _summary(Map<String, dynamic> counts) {
    const metrics = {
      'userProfiles': ('Firestore user profiles', Icons.people_outline),
      'pets': ('Registered pets', Icons.pets),
      'lostPets': ('Active lost pets', Icons.location_searching),
      'securityEvents': ('Retained security events', Icons.shield_outlined),
    };
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 14.0;
        final columns = constraints.maxWidth >= 900
            ? 4
            : (constraints.maxWidth >= 460 ? 2 : 1);
        final width = (constraints.maxWidth - (columns - 1) * gap) / columns;
        final typography = Theme.of(context).textTheme;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final entry in metrics.entries)
              SizedBox(
                width: width,
                child: _panel(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CircleAvatar(
                          backgroundColor: _greenTint,
                          foregroundColor: _green,
                          child: Icon(entry.value.$2),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          counts[entry.key].toString(),
                          style: typography.headlineMedium?.copyWith(
                            color: _green,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(entry.value.$1, style: typography.titleSmall),
                        if (entry.key == 'userProfiles')
                          Text(
                            'Registered accounts are listed under Users.',
                            style: typography.bodySmall,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _table(Map<String, dynamic> page) {
    final columns = switch (_section) {
      _Section.users => {
        'name': 'Name',
        'id': 'User ID',
        'createdAt': 'Created',
      },
      _Section.securityLogs => {
        'action': 'Action',
        'petId': 'Pet ID',
        'createdAt': 'Recorded',
      },
      _ => {
        'name': 'Name',
        'species': 'Species',
        'breed': 'Breed',
        'id': 'Pet ID',
        'lostMode': 'Lost mode',
      },
    };
    final records = page['rows'] as List;
    final next = page['nextCursor'] as String?;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_section == _Section.users) ...[
          const Text('Registered Firebase Authentication accounts'),
          const SizedBox(height: 12),
        ],
        if (records.isEmpty)
          _StatusPanel(
            icon: _section.icon,
            title: _section == _Section.lostPets
                ? 'No active lost pets'
                : 'No records to display',
            description: _section == _Section.lostPets
                ? 'Pets will appear here when Lost Pet Mode is active.'
                : 'There are no records on this page.',
          )
        else
          LayoutBuilder(
            builder: (context, constraints) => _panel(
              child: Scrollbar(
                controller: _tableScroll,
                thumbVisibility: true,
                child: ScrollConfiguration(
                  behavior: ScrollConfiguration.of(context)
                      .copyWith(scrollbars: false),
                  child: SingleChildScrollView(
                    controller: _tableScroll,
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(bottom: 10),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minWidth: constraints.maxWidth,
                      ),
                      child: DataTable(
                        headingRowColor: const WidgetStatePropertyAll(
                          _greenTint,
                        ),
                        headingTextStyle: const TextStyle(
                          color: _green,
                          fontWeight: FontWeight.w700,
                        ),
                        columns: [
                          for (final title in columns.values)
                            DataColumn(label: Text(title)),
                        ],
                        rows: [
                          for (final record in records)
                            DataRow(
                              cells: [
                                for (final field in columns.keys)
                                  DataCell(_cell(field, record[field])),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (_cursor != null || next != null) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            children: [
              if (_cursor != null)
                TextButton(
                  onPressed: () => _load(_section),
                  child: const Text('First page'),
                ),
              if (next != null)
                TextButton(
                  onPressed: () => _load(_section, next),
                  child: const Text('Next page'),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _cell(String field, Object? value) {
    if (value == null || value == '') return const Text('—');
    if ((field == 'id' || field == 'petId') && value is String) {
      final shortId = value.length > 16
          ? '${value.substring(0, 8)}…${value.substring(value.length - 4)}'
          : value;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Tooltip(
            message: value,
            child: Text(
              shortId,
              style: const TextStyle(fontFamily: 'monospace'),
            ),
          ),
          IconButton(
            tooltip: 'Copy full ID',
            icon: const Icon(Icons.copy_outlined, size: 16),
            onPressed: () => _copyId(value),
          ),
        ],
      );
    }
    if (field == 'createdAt' && value is String) {
      final date = DateTime.tryParse(value)?.toUtc();
      if (date == null) return const Text('—');
      final localizations = MaterialLocalizations.of(context);
      final time = localizations.formatTimeOfDay(
        TimeOfDay.fromDateTime(date),
        alwaysUse24HourFormat: true,
      );
      return Text('${localizations.formatShortDate(date)}, $time UTC');
    }
    if (field == 'action') {
      return Text(switch (value) {
        'LOST_MODE_ACTIVATED' => 'Lost Pet Mode activated',
        'LOST_MODE_DEACTIVATED' => 'Lost Pet Mode deactivated',
        'PET_DELETED' => 'Pet deleted',
        'QR_TAG_REPLACED' => 'QR tag replaced',
        'QR_TAG_REVOKED' => 'QR tag revoked',
        'QR_TAG_ISSUED' => 'QR tag issued',
        _ => 'Other security event',
      });
    }
    final label = switch (value) {
      true => 'Active',
      false => 'Normal',
      _ => value.toString(),
    };
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 230),
      child: Text(label, overflow: TextOverflow.ellipsis),
    );
  }

  Future<void> _copyId(String id) async {
    var message = 'Full ID copied.';
    try {
      await Clipboard.setData(ClipboardData(text: id));
    } catch (_) {
      message = 'Unable to copy the ID.';
    }
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }
}
