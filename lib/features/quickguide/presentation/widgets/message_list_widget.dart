import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/features/teaching/data/models/conversation_message_model.dart';
import 'package:studyking/features/teaching/presentation/widgets/chat_bubble.dart';

class MessageListWidget extends StatelessWidget {
  final List<ConversationMessage> messages;
  final ScrollController scrollController;
  final bool reduceMotion;

  /// Optional widgets that scroll together with the messages, above the
  /// first and below the last message. Used for content that must not
  /// steal height from the message list on short viewports (#1613).
  final Widget? header;
  final Widget? footer;

  const MessageListWidget({
    super.key,
    required this.messages,
    required this.scrollController,
    this.reduceMotion = false,
    this.header,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    final headerCount = header == null ? 0 : 1;
    final footerCount = footer == null ? 0 : 1;
    return ListView.builder(
      controller: scrollController,
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: messages.length + headerCount + footerCount,
      itemBuilder: (context, index) {
        if (headerCount == 1 && index == 0) return header!;
        final messageIndex = index - headerCount;
        if (messageIndex < messages.length) {
          final message = messages[messageIndex];
          return ChatBubble(message: message, reduceMotion: reduceMotion);
        }
        return footer!;
      },
    );
  }
}
