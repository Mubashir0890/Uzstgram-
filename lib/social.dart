import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'main.dart';

String get me => db.auth.currentUser!.id;

Future<void> attempt(BuildContext c, Future<void> Function() job) async {
  try {
    await job();
  } catch (e) {
    if (c.mounted) say(c, 'Xatolik: $e');
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomeState();
}

class _HomeState extends State<HomePage> {
  int tab = 0, version = 0;
  bool admin = false, busy = false;

  @override
  void initState() {
    super.initState();
    attempt(context, () async {
      final a = await db.rpc('is_admin') == true;
      if (mounted) setState(() => admin = a);
    });
  }

  Future<void> addPost() async {
    final f = await ImagePicker()
        .pickImage(source: ImageSource.gallery, maxWidth: 1080, imageQuality: 70);
    if (f == null || !mounted) return;
    final text = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Yangi post'),
        content: TextField(
            controller: text,
            maxLength: 500,
            decoration: const InputDecoration(labelText: 'Izoh matni')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c), child: const Text('Bekor')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Joylash')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => busy = true);
    await attempt(context, () async {
      final path = '$me/${DateTime.now().millisecondsSinceEpoch}.jpg';
      await db.storage.from('posts').uploadBinary(path, await f.readAsBytes(),
          fileOptions: const FileOptions(contentType: 'image/jpeg'));
      await db.from('posts').insert({'image_path': path, 'caption': text.text});
    });
    if (mounted) {
      setState(() {
        busy = false;
        tab = 0;
        version++;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Column(children: [
          if (busy) const SafeArea(child: LinearProgressIndicator()),
          Expanded(
            child: [
              Feed(key: ValueKey(version), admin: admin),
              const SearchPage(),
              const ProfilePage(),
            ][tab],
          ),
        ]),
        bottomNavigationBar: NavigationBar(
          selectedIndex: tab == 2 ? 3 : tab,
          onDestinationSelected: (i) {
            if (i == 2) {
              if (!busy) addPost();
            } else {
              setState(() => tab = i == 3 ? 2 : i);
            }
          },
          destinations: const [
            NavigationDestination(icon: Icon(Icons.home), label: 'Lenta'),
            NavigationDestination(icon: Icon(Icons.search), label: 'Qidiruv'),
            NavigationDestination(icon: Icon(Icons.add_box), label: 'Joylash'),
            NavigationDestination(icon: Icon(Icons.person), label: 'Profil'),
          ],
        ),
      );
}

class Feed extends StatefulWidget {
  const Feed({super.key, required this.admin});
  final bool admin;
  @override
  State<Feed> createState() => _FeedState();
}

class _FeedState extends State<Feed> {
  List<Map<String, dynamic>> posts = [];
  bool following = false, loading = true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    await attempt(context, () async {
      var q = db.from('posts').select(
          '*, profiles!posts_user_id_fkey(username), likes(user_id), comments(count)');
      if (following) {
        final f =
            await db.from('follows').select('following').eq('follower', me);
        q = q.inFilter('user_id', [for (final x in f) x['following']]);
      }
      posts = await q.order('created_at', ascending: false).limit(50);
    });
    if (mounted) setState(() => loading = false);
  }

  Future<void> act(Future<void> Function() job) async {
    await attempt(context, job);
    if (mounted) await load();
  }

  Widget card(Map<String, dynamic> p) {
    final liked = (p['likes'] as List).any((l) => l['user_id'] == me);
    final mine = p['user_id'] == me;
    final name = p['profiles']['username'];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ListTile(
        title: Text(name, style: const TextStyle(fontWeight: FontWeight.bold)),
        onTap: () => openUser(context, p['user_id']),
        trailing: PopupMenuButton<String>(
          onSelected: (v) => act(() async {
            if (v == 'delete') {
              await db.from('posts').delete().eq('id', p['id']);
              await db.storage.from('posts').remove([p['image_path']]);
            } else {
              await db.from('reports').insert({'post_id': p['id']});
              if (mounted) say(context, 'Shikoyat yuborildi');
            }
          }),
          itemBuilder: (_) => [
            if (mine || widget.admin)
              const PopupMenuItem(value: 'delete', child: Text('O‘chirish')),
            if (!mine)
              const PopupMenuItem(value: 'report', child: Text('Shikoyat')),
          ],
        ),
      ),
      Image.network(db.storage.from('posts').getPublicUrl(p['image_path']),
          width: double.infinity, fit: BoxFit.fitWidth),
      Row(children: [
        IconButton(
          icon: Icon(liked ? Icons.favorite : Icons.favorite_border,
              color: liked ? Colors.red : null),
          onPressed: () => act(() async {
            if (liked) {
              await db.from('likes').delete().match(
                  {'post_id': p['id'], 'user_id': me});
            } else {
              await db.from('likes').insert({'post_id': p['id']});
            }
          }),
        ),
        Text('${(p['likes'] as List).length}'),
        IconButton(
          icon: const Icon(Icons.chat_bubble_outline),
          onPressed: () async {
            await showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                builder: (_) => Comments(p['id'], widget.admin));
            if (mounted) load();
          },
        ),
        Text('${p['comments'][0]['count']}'),
      ]),
      if ((p['caption'] ?? '') != '')
        Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text('$name: ${p['caption']}')),
    ]);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text(appName), actions: [
          TextButton(
            onPressed: () {
              following = !following;
              load();
            },
            child: Text(following ? 'Obunalar' : 'Hammasi'),
          ),
          if (widget.admin)
            IconButton(
                icon: const Icon(Icons.flag),
                onPressed: () => Navigator.push(context,
                    MaterialPageRoute(builder: (_) => const Reports()))),
        ]),
        body: loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: load,
                child: ListView(children: [
                  if (posts.isEmpty)
                    const ListTile(title: Text('Hozircha post yo‘q')),
                  for (final p in posts) card(p),
                ]),
              ),
      );
}

class Comments extends StatefulWidget {
  const Comments(this.postId, this.admin, {super.key});
  final int postId;
  final bool admin;
  @override
  State<Comments> createState() => _CommentsState();
}

class _CommentsState extends State<Comments> {
  final text = TextEditingController();
  List<Map<String, dynamic>> list = [];

  @override
  void initState() {
    super.initState();
    act(() async {});
  }

  Future<void> act(Future<void> Function() job) => attempt(context, () async {
        await job();
        final r = await db
            .from('comments')
            .select('*, profiles!comments_user_id_fkey(username)')
            .eq('post_id', widget.postId)
            .order('created_at');
        if (mounted) setState(() => list = r);
      });

  @override
  Widget build(BuildContext context) => Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SizedBox(
          height: 420,
          child: Column(children: [
            Expanded(
              child: ListView(children: [
                for (final m in list)
                  ListTile(
                    title: Text(m['profiles']['username']),
                    subtitle: Text(m['body']),
                    trailing: IconButton(
                      icon: Icon(m['user_id'] == me || widget.admin
                          ? Icons.delete_outline
                          : Icons.flag_outlined),
                      onPressed: () => act(() async {
                        if (m['user_id'] == me || widget.admin) {
                          await db.from('comments').delete().eq('id', m['id']);
                        } else {
                          await db
                              .from('reports')
                              .insert({'comment_id': m['id']});
                          if (context.mounted) say(context, 'Yuborildi');
                        }
                      }),
                    ),
                  ),
              ]),
            ),
            TextField(
              controller: text,
              maxLength: 300,
              decoration: InputDecoration(
                hintText: 'Izoh yozing',
                suffixIcon: IconButton(
                  icon: const Icon(Icons.send),
                  onPressed: () {
                    final body = text.text.trim();
                    if (body.isEmpty) return;
                    text.clear();
                    act(() => db
                        .from('comments')
                        .insert({'post_id': widget.postId, 'body': body}));
                  },
                ),
              ),
            ),
          ]),
        ),
      );
}

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});
  @override
  State<SearchPage> createState() => _SearchState();
}

class _SearchState extends State<SearchPage> {
  List<Map<String, dynamic>> users = [];

  Future<void> find(String s) => attempt(context, () async {
        final r = s.trim().isEmpty
            ? <Map<String, dynamic>>[]
            : await db
                .from('profiles')
                .select()
                .ilike('username', '%${s.trim()}%')
                .limit(20);
        if (mounted) setState(() => users = r);
      });

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
            title: TextField(
                onChanged: find,
                decoration:
                    const InputDecoration(hintText: 'Username qidirish'))),
        body: ListView(children: [
          for (final u in users)
            ListTile(
                title: Text(u['username']),
                subtitle: Text(u['name'] ?? ''),
                onTap: () => openUser(context, u['id'])),
        ]),
      );
}

Future<void> openUser(BuildContext context, String id) async {
  if (id == me) return;
  await attempt(context, () async {
    final u = await db.from('profiles').select().eq('id', id).single();
    bool follows = await db
            .from('follows')
            .select()
            .match({'follower': me, 'following': id}).maybeSingle() !=
        null;
    bool blocked = await db
            .from('blocks')
            .select()
            .match({'blocker': me, 'blocked': id}).maybeSingle() !=
        null;
    if (!context.mounted) return;
    await showModalBottomSheet(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (c, set) => Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(u['username']), subtitle: Text(u['bio'] ?? '')),
          FilledButton(
            onPressed: () => attempt(c, () async {
              if (follows) {
                await db
                    .from('follows')
                    .delete()
                    .match({'follower': me, 'following': id});
              } else {
                await db.from('follows').insert({'following': id});
              }
              set(() => follows = !follows);
            }),
            child: Text(follows ? 'Obunani bekor qilish' : 'Obuna bo‘lish'),
          ),
          TextButton(
            onPressed: () => attempt(c, () async {
              if (blocked) {
                await db
                    .from('blocks')
                    .delete()
                    .match({'blocker': me, 'blocked': id});
              } else {
                await db.from('blocks').insert({'blocked': id});
              }
              set(() => blocked = !blocked);
            }),
            child: Text(blocked ? 'Blokdan chiqarish' : 'Bloklash'),
          ),
          const SizedBox(height: 24),
        ]),
      ),
    );
  });
}

class Reports extends StatefulWidget {
  const Reports({super.key});
  @override
  State<Reports> createState() => _ReportsState();
}

class _ReportsState extends State<Reports> {
  List<Map<String, dynamic>> list = [];

  @override
  void initState() {
    super.initState();
    act(() async {});
  }

  Future<void> act(Future<void> Function() job) => attempt(context, () async {
        await job();
        final r = await db
            .from('reports')
            .select('*, posts(image_path), comments(body)');
        if (mounted) setState(() => list = r);
      });

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Shikoyatlar')),
        body: ListView(children: [
          for (final r in list)
            Column(children: [
              if (r['posts'] != null)
                Image.network(
                    db.storage
                        .from('posts')
                        .getPublicUrl(r['posts']['image_path']),
                    height: 220),
              if (r['comments'] != null) Text(r['comments']['body']),
              OverflowBar(children: [
                TextButton(
                    onPressed: () => act(() =>
                        db.from('reports').delete().eq('id', r['id'])),
                    child: const Text('Qoldirish')),
                FilledButton(
                    onPressed: () => act(() async {
                          if (r['post_id'] != null) {
                            await db
                                .from('posts')
                                .delete()
                                .eq('id', r['post_id']);
                            await db.storage
                                .from('posts')
                                .remove([r['posts']['image_path']]);
                          } else {
                            await db
                                .from('comments')
                                .delete()
                                .eq('id', r['comment_id']);
                          }
                        }),
                    child: const Text('O‘chirish')),
              ]),
            ]),
        ]),
      );
}
