import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'social.dart';

const appName = 'Uzstgram';
const blue = Color(0xFF1665D8), green = Color(0xFF12A87B);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(
    url: const String.fromEnvironment('SUPABASE_URL'),
    anonKey: const String.fromEnvironment('SUPABASE_KEY'),
  );
  runApp(const App());
}

SupabaseClient get db => Supabase.instance.client;

void say(BuildContext c, String text) =>
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(text)));

ThemeData theme(Brightness b) => ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: blue, brightness: b)
          .copyWith(surface: b == Brightness.light ? Colors.white : Colors.black),
      inputDecorationTheme:
          const InputDecorationTheme(border: OutlineInputBorder()),
    );

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: appName,
        debugShowCheckedModeBanner: false,
        theme: theme(Brightness.light),
        darkTheme: theme(Brightness.dark),
        home: StreamBuilder<AuthState>(
          stream: db.auth.onAuthStateChange,
          builder: (_, __) => db.auth.currentSession == null
              ? const AuthPage()
              : const HomePage(),
        ),
      );
}

class AuthPage extends StatefulWidget {
  const AuthPage({super.key});
  @override
  State<AuthPage> createState() => _AuthState();
}

class _AuthState extends State<AuthPage> {
  final email = TextEditingController();
  final pass = TextEditingController();
  final username = TextEditingController();
  bool signUp = false, busy = false;

  Future<void> submit() async {
    final u = username.text.trim().toLowerCase();
    if (signUp && !RegExp(r'^[a-z0-9_.]{3,20}$').hasMatch(u)) {
      return say(context, 'Username: 3-20 ta lotin harfi, raqam, _ yoki nuqta');
    }
    setState(() => busy = true);
    try {
      if (signUp) {
        final r = await db.auth.signUp(
            email: email.text.trim(),
            password: pass.text,
            data: {'username': u});
        if (r.session == null && mounted) {
          say(context, 'Emailingizga kelgan havolani tasdiqlang');
        }
      } else {
        await db.auth.signInWithPassword(
            email: email.text.trim(), password: pass.text);
      }
    } on AuthException catch (e) {
      if (mounted) {
        say(context, signUp
            ? 'Ro‘yxatdan o‘tilmadi (username band bo‘lishi mumkin): ${e.message}'
            : 'Kirib bo‘lmadi: ${e.message}');
      }
    } catch (_) {
      if (mounted) say(context, 'Internetni tekshiring');
    }
    if (mounted) setState(() => busy = false);
  }

  Widget field(TextEditingController c, String label, {bool hide = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
            controller: c,
            obscureText: hide,
            decoration: InputDecoration(labelText: label)),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(24),
            children: [
              ShaderMask(
                shaderCallback: (r) =>
                    const LinearGradient(colors: [blue, green]).createShader(r),
                child: const Text(appName,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 40,
                        fontWeight: FontWeight.w800,
                        color: Colors.white)),
              ),
              const SizedBox(height: 32),
              if (signUp) field(username, 'Username'),
              field(email, 'Email'),
              field(pass, 'Parol (kamida 6 belgi)', hide: true),
              FilledButton(
                onPressed: busy ? null : submit,
                child: Text(signUp ? 'Ro‘yxatdan o‘tish' : 'Kirish'),
              ),
              TextButton(
                onPressed: () => setState(() => signUp = !signUp),
                child: Text(signUp
                    ? 'Akkauntim bor, kirish'
                    : 'Yangi akkaunt ochish'),
              ),
            ],
          ),
        ),
      );
}

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});
  @override
  State<ProfilePage> createState() => _ProfileState();
}

class _ProfileState extends State<ProfilePage> {
  final name = TextEditingController();
  final bio = TextEditingController();
  String username = '';
  String? avatar;
  bool busy = true;
  String get id => db.auth.currentUser!.id;

  @override
  void initState() {
    super.initState();
    run(() async {
      final p = await db.from('profiles').select().eq('id', id).single();
      username = p['username'];
      name.text = p['name'] ?? '';
      bio.text = p['bio'] ?? '';
      avatar = p['avatar_url'];
    });
  }

  Future<void> run(Future<void> Function() job) async {
    setState(() => busy = true);
    try {
      await job();
    } catch (e) {
      if (mounted) say(context, 'Xatolik: $e');
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> pickAvatar() async {
    final f = await ImagePicker()
        .pickImage(source: ImageSource.gallery, maxWidth: 512, imageQuality: 75);
    if (f == null) return;
    await run(() async {
      final path = '$id/avatar.jpg';
      final store = db.storage.from('avatars');
      await store.uploadBinary(path, await f.readAsBytes(),
          fileOptions:
              const FileOptions(upsert: true, contentType: 'image/jpeg'));
      final url =
          '${store.getPublicUrl(path)}?v=${DateTime.now().millisecondsSinceEpoch}';
      await db.from('profiles').update({'avatar_url': url}).eq('id', id);
      avatar = url;
    });
  }

  Future<void> save() => run(() async {
        await db.from('profiles').update(
            {'name': name.text.trim(), 'bio': bio.text.trim()}).eq('id', id);
        if (mounted) say(context, 'Saqlandi');
      });

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(username), actions: [
          IconButton(
              tooltip: 'Chiqish',
              onPressed: () => db.auth.signOut(),
              icon: const Icon(Icons.logout)),
        ]),
        body: ListView(padding: const EdgeInsets.all(24), children: [
          if (busy) const LinearProgressIndicator(),
          Center(
            child: GestureDetector(
              onTap: busy ? null : pickAvatar,
              child: CircleAvatar(
                radius: 52,
                backgroundImage:
                    avatar == null ? null : NetworkImage(avatar!),
                child: avatar == null
                    ? const Icon(Icons.add_a_photo, size: 32)
                    : null,
              ),
            ),
          ),
          const SizedBox(height: 24),
          TextField(
              controller: name,
              maxLength: 40,
              decoration: const InputDecoration(labelText: 'Ism')),
          TextField(
              controller: bio,
              maxLength: 150,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Bio')),
          FilledButton(
              onPressed: busy ? null : save, child: const Text('Saqlash')),
        ]),
      );
}
