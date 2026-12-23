import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

/// Same chat palette as VsColors in the desktop agent, adapted for touch.
class AgentChatColors {
  AgentChatColors(BuildContext context)
    : dark = Theme.of(context).brightness == Brightness.dark;
  final bool dark;
  Color get background =>
      dark ? const Color(0xff1f1f1f) : const Color(0xfff3f3f3);
  Color get card => dark ? const Color(0xff282828) : Colors.white;
  Color get border => dark ? const Color(0xff3c3c3c) : const Color(0xffdadada);
  Color get text => dark ? const Color(0xffe4e4e4) : const Color(0xff1f1f1f);
  Color get muted => dark ? const Color(0xff9a9a9a) : const Color(0xff6f6f6f);
  Color get code => dark ? const Color(0xff2d2d2d) : const Color(0xffefefef);
  Color get accent => const Color(0xff0a6ed1);
  Color get error => dark ? const Color(0xfff48771) : const Color(0xffc72e2e);
}

Uri? agentExternalLink(String? href) {
  final uri = href == null ? null : Uri.tryParse(href);
  if (uri == null ||
      !{'http', 'https'}.contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty)
    return null;
  return uri;
}

class AgentMarkdown extends StatelessWidget {
  const AgentMarkdown(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) {
    final colors = AgentChatColors(context);
    final base = TextStyle(fontSize: 14, height: 1.45, color: colors.text);
    final style = MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
      p: base,
      listBullet: base,
      strong: base.copyWith(fontWeight: FontWeight.w700),
      em: base.copyWith(fontStyle: FontStyle.italic),
      h1: base.copyWith(fontSize: 20, fontWeight: FontWeight.w700),
      h2: base.copyWith(fontSize: 18, fontWeight: FontWeight.w700),
      h3: base.copyWith(fontSize: 16, fontWeight: FontWeight.w700),
      a: base.copyWith(
        color: colors.accent,
        decoration: TextDecoration.underline,
      ),
      code: base.copyWith(
        fontFamily: 'monospace',
        fontSize: 13,
        backgroundColor: colors.code,
        color: colors.dark ? const Color(0xfff07178) : const Color(0xffb4262b),
      ),
      codeblockDecoration: BoxDecoration(
        color: colors.code,
        borderRadius: BorderRadius.circular(4),
      ),
      codeblockPadding: const EdgeInsets.all(10),
      tableHead: base.copyWith(fontWeight: FontWeight.w700),
      tableBody: base,
      tableBorder: TableBorder.all(color: colors.border),
      tableColumnWidth: const IntrinsicColumnWidth(),
      tableScrollbarThumbVisibility: true,
      tableCellsPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      blockquoteDecoration: BoxDecoration(
        border: Border(left: BorderSide(color: colors.border, width: 3)),
      ),
      horizontalRuleDecoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.border)),
      ),
    );
    return MarkdownBody(
      data: text,
      selectable: true,
      fitContent: false,
      styleSheet: style,
      // Rendered messages must not make unsolicited network requests for images.
      // Protected application attachments still use their authenticated buttons.
      imageBuilder: (_, __, alt) => Text(
        alt?.isNotEmpty == true ? '[Imagem: $alt]' : '[Imagem]',
        style: base.copyWith(color: colors.muted),
      ),
      onTapLink: (_, href, __) async {
        final uri = agentExternalLink(href);
        var opened = false;
        if (uri != null) {
          try {
            opened =
                await const MethodChannel(
                  'br.ufu.gestor.mobile/external-links',
                ).invokeMethod<bool>('open', {'url': uri.toString()}) ??
                false;
          } on PlatformException {
            opened = false;
          }
        }
        if (!opened && context.mounted)
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(content: Text('Não foi possível abrir este link.')),
          );
      },
    );
  }
}

class AgentChatMessage extends StatelessWidget {
  const AgentChatMessage({
    super.key,
    required this.role,
    required this.text,
    this.actions = const [],
  });
  final String role, text;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) {
    final colors = AgentChatColors(context);
    final user = role == 'user';
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (role == 'assistant')
          AgentMarkdown(text)
        else
          SelectableText(
            text,
            style: TextStyle(
              fontSize: 14,
              height: 1.45,
              color: role == 'error'
                  ? colors.error
                  : user
                  ? colors.text
                  : colors.muted,
            ),
          ),
        ...actions,
      ],
    );
    if (user)
      return Container(
        margin: const EdgeInsets.only(top: 14, bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: colors.card,
          border: Border.all(color: colors.border),
          borderRadius: BorderRadius.circular(6),
        ),
        child: body,
      );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 9, right: 10),
            child: Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: role == 'error' ? colors.error : colors.muted,
              ),
            ),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}
