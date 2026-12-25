import 'package:hive/hive.dart';
import 'package:studyking/features/flashcards/data/adapters/flashcard_adapters.dart';

void registerFlashcardAdapters() {
  if (!Hive.isAdapterRegistered(38)) {
    Hive.registerAdapter(FlashcardAdapter());
  }
  if (!Hive.isAdapterRegistered(39)) {
    Hive.registerAdapter(StudyGuideAdapter());
  }
  if (!Hive.isAdapterRegistered(40)) {
    Hive.registerAdapter(ConceptMapAdapter());
  }
  if (!Hive.isAdapterRegistered(41)) {
    Hive.registerAdapter(ConceptNodeAdapter());
  }
  if (!Hive.isAdapterRegistered(42)) {
    Hive.registerAdapter(ConceptEdgeAdapter());
  }
}
