/// Генератор карточек без текстового материала: тема (prompt-only) и сканы.
///
/// Заменяет прежний v3-фасад для двух режимов, где нет смысловых единиц P1:
/// * prompt-only — пользователь задал только тему/пожелания;
/// * скан без текстового слоя — материал приходит вложениями (vision-части).
///
/// Контракт P4 тот же, что у [UnitCardsGenerator]: один `UnitReply` на каждый
/// `UnitCardRequest`. Материала в `<materials>` нет (`<materials></materials>`),
/// тема остаётся в `<wishes>`, вложения уходят `images`. Квота режется на части
/// по [kRoundMaxCardsPerRequest], ответы склеиваются.
library;

import 'package:tezo/api/generation/cards_part_generator.dart';
import 'package:tezo/api/generation/payload_card_caller.dart';
import 'package:tezo/domain/generation/acceptance/pipeline.dart';
import 'package:tezo/domain/generation/acceptance/round_loop.dart';
import 'package:tezo/domain/generation/document_image.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/generation/shortfall_reason.dart';

/// Генератор карточек по теме/скану (порт [GenerationRoundGenerator]).
class PromptOnlyCardsGenerator implements GenerationRoundGenerator {
  /// Создаёт генератор.
  PromptOnlyCardsGenerator({
    required this.caller,
    required this.account,
    this.wishes,
    this.attachments = const <GenerationAttachment>[],
    this.documentImages = const <DocumentImage>[],
    this.outputTokensPerCard = kRoundDefaultOutputTokensPerCard,
  });

  /// Production-сервис вызова модели.
  final PayloadCardCaller caller;

  /// Аккаунт провайдера.
  final ProviderAccount account;

  /// Тема/пожелания (единственный материал prompt-only).
  final String? wishes;

  /// Вложения: изображения или страницы PDF-скана.
  final List<GenerationAttachment> attachments;

  /// Изображения документов (сканы/визуальные области) для каталога и Vision.
  final List<DocumentImage> documentImages;

  /// Оценка вывода на карточку.
  final int outputTokensPerCard;

  TokenUsage? _usage;

  /// Суммарный расход провайдера за прогон.
  TokenUsage? get usage => _usage;

  int _httpCalls = 0;

  /// Сколько HTTP-вызовов сделано.
  int get httpCalls => _httpCalls;

  int _returnedCards = 0;

  /// Сколько карточек вернула модель.
  int get returnedCards => _returnedCards;

  final Map<String, int> _returnedByUnit = <String, int>{};

  /// Сколько карточек модели пришлось на каждый юнит.
  Map<String, int> get returnedByUnit =>
      Map<String, int>.unmodifiable(_returnedByUnit);

  @override
  Future<RoundReply> generate(RoundRequest request) async {
    final List<UnitReply> replies = <UnitReply>[];
    var httpCalls = 0;
    final CardsPartGenerator part = CardsPartGenerator(
      caller: caller,
      account: account,
      wishes: wishes,
      attachments: attachments,
      documentImages: documentImages,
      outputTokensPerCard: outputTokensPerCard,
    );
    for (final UnitCardRequest unitRequest in request.units) {
      if (unitRequest.repairItems.isNotEmpty) {
        // P6 в режиме без материала не включён (критику нечего проверять);
        // молча объявить материал исчерпанным нельзя.
        throw UnsupportedError(
          'Раунд починки P6 не поддерживается без текстового материала',
        );
      }
      final List<Map<String, Object?>> payloads = <Map<String, Object?>>[];
      var fewFacts = false;
      ShortfallReason? modelShortfall;
      var truncatedChunks = 0;
      var salvagedCards = 0;
      var remaining = unitRequest.requested;
      while (remaining > 0) {
        final int partSize = remaining < kRoundMaxCardsPerRequest
            ? remaining
            : kRoundMaxCardsPerRequest;
        final CardsPartResult result = await part.generate(
          materialsText: '',
          coverageBlock: unitRequest.coverageBlock,
          outline: '',
          limit: partSize,
        );
        httpCalls += result.calls;
        truncatedChunks += result.truncated ? 1 : 0;
        salvagedCards += result.salvagedCards;
        _usage = CardsPartGenerator.addUsage(_usage, result.usage);
        final int produced = result.payloads.length;
        payloads.addAll(result.payloads);
        modelShortfall ??= result.shortfall;
        // GH-02: исчерпание материала — только `fewFacts`.
        fewFacts = fewFacts || result.shortfall == ShortfallReason.fewFacts;
        // GH-02: частичный ответ без сообщения о нехватке материала не
        // обрывает добор остатка квоты.
        remaining -= produced < partSize ? produced : partSize;
        if (produced == 0 || result.shortfall != null) break;
      }
      _returnedCards += payloads.length;
      _returnedByUnit[unitRequest.unitId] =
          (_returnedByUnit[unitRequest.unitId] ?? 0) + payloads.length;
      replies.add(
        UnitReply(
          unitId: unitRequest.unitId,
          cards: <AcceptanceCard>[
            for (final Map<String, Object?> payload in payloads)
              AcceptanceCard(payload, sourceUnitId: unitRequest.unitId),
          ],
          fewFacts: fewFacts,
          shortfallReason: modelShortfall,
          truncatedChunks: truncatedChunks,
          salvagedCards: salvagedCards,
        ),
      );
    }
    _httpCalls += httpCalls;
    return RoundReply(units: replies, httpCalls: httpCalls);
  }
}
