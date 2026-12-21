//
// This source file is part of the My Heart Counts Study Definitions open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University and the project authors (see CONTRIBUTORS.md)
//
// SPDX-License-Identifier: MIT
//

#if canImport(GroveQuestionnaireFHIR)
import GroveQuestionnaireFHIR
#endif
@_spi(APISupport)
import GroveStudyDefinition
import MHCStudyDefinition
import ModelsR4
import Testing


/// Keeps the questions that follow up on a "not X" answer hidden until that answer is given.
///
/// FHIR's `!=` also holds for an unanswered question, so each such condition is paired with `exists`.
@Suite
struct ConditionalQuestionTests {
    /// A question shown for every answer to `source` except `excluded`.
    private struct Conditional {
        let questionnaire: String
        let group: String?
        let question: String
        let source: String
        let excluded: String
    }

    private static let conditionals = [
        Conditional(
            questionnaire: "HeartRisk",
            group: "heart-risk",
            question: "1dd68d12-16b1-460c-81b2-580dd8abfa40",
            source: "c304d2ba-1520-4758-94e6-02cc38e71b3e",
            excluded: "no"
        ),
        Conditional(
            questionnaire: "HeartRisk",
            group: "heart-risk",
            question: "69864f3a-cf8d-4204-97da-f76e378ccee4",
            source: "6adb64f0-e7bb-4709-fd86-83e54f7e8e40",
            excluded: "none-of-the-above"
        ),
        Conditional(
            questionnaire: "HeartRisk",
            group: "heart-risk",
            question: "138179bf-4817-4595-95bc-4ff9d1439723",
            source: "46b0db46-b4a7-4d2f-97af-32e2230ec9f7",
            excluded: "none-of-the-above"
        ),
        Conditional(
            questionnaire: "DiseaseQOL",
            group: nil,
            question: "a4780a1c-6710-4a82-87e4-72e0cfe460a9",
            source: "6fd91d7e-b32e-422f-8873-855bf67b7eef",
            excluded: "none-of-the-above-"
        )
    ]


    @Test(arguments: StudyVariant.allCases)
    func notEqualConditionsRequireAnAnswer(variant: StudyVariant) throws {
        try StudyBundleFixture.withExportedStudyBundle(variant: variant) { bundle in
            for name in StudyBundleFixture.questionnaireNames(in: bundle) {
                let questionnaire = try #require(bundle.questionnaire(named: name))
                for item in Self.allItems(in: questionnaire.item ?? []) {
                    let conditions = item.enableWhen ?? []
                    for condition in conditions where condition.operator.value == .notEqual {
                        let requiresAnswer = conditions.contains {
                            $0.question == condition.question && $0.operator.value == .exists && $0.answer == .boolean(true)
                        }
                        #expect(
                            requiresAnswer && item.enableBehavior?.value == .all,
                            "\(name): '\(item.linkId.value?.string ?? "")' must also require an answer to the question it depends on"
                        )
                    }
                }
            }
        }
    }


    #if canImport(GroveQuestionnaireFHIR)
    /// Answers each conditional question next to every possible answer to its source, and next to none:
    /// Grove refuses the answer exactly where the question is hidden.
    @Test(arguments: StudyVariant.allCases)
    func followUpIsShownOnlyForOtherAnswers(variant: StudyVariant) throws {
        try StudyBundleFixture.withExportedStudyBundle(variant: variant) { bundle in
            for conditional in Self.conditionals {
                let questionnaire = try #require(bundle.questionnaire(named: conditional.questionnaire))
                let source = try #require(Self.allItems(in: questionnaire.item ?? []).first { $0.linkId.value?.string == conditional.source })
                let options = (source.answerOption ?? []).compactMap { option -> Coding? in
                    guard case .coding(let coding) = option.value else {
                        return nil
                    }
                    return coding
                }
                #expect(options.contains { $0.code?.value?.string == conditional.excluded })
                for answer in [nil] + options {
                    let code = answer?.code?.value?.string
                    #expect(
                        try Self.isShown(conditional, in: questionnaire, whenSourceIs: answer) == (code != nil && code != conditional.excluded),
                        "\(conditional.questionnaire): wrong visibility of '\(conditional.question)' for \(code ?? "no answer")"
                    )
                }
            }
        }
    }
    #endif
}


extension ConditionalQuestionTests {
    private static func allItems(in items: [QuestionnaireItem]) -> [QuestionnaireItem] {
        items.flatMap { [$0] + allItems(in: $0.item ?? []) }
    }

    #if canImport(GroveQuestionnaireFHIR)
    private static func isShown(
        _ conditional: Conditional,
        in questionnaire: ModelsR4.Questionnaire,
        whenSourceIs answer: Coding?
    ) throws -> Bool {
        var items: [QuestionnaireResponseItem] = []
        if let answer {
            let coding = Coding(code: answer.code, system: answer.system)
            items.append(ResponseFixture.item(conditional.source, answer: QuestionnaireResponseItemAnswer(value: .coding(coding))))
        }
        items.append(ResponseFixture.item(conditional.question, answer: QuestionnaireResponseItemAnswer(value: .boolean(true))))
        let response = try ResponseFixture.completed(
            questionnaire,
            in: try #require(questionnaire.language),
            identifier: "conditional-question-contract",
            items: conditional.group.map { [ResponseFixture.item($0, children: items)] } ?? items
        )
        let evaluator = try PairExpressionEvaluator.fhirPath(questionnaire: questionnaire, response: response)
        let issues = PairValidator(expressionEvaluator: evaluator).issues(questionnaire: questionnaire, response: response)
        let unexpected = issues.filter { $0.code != .itemDisabled }
        #expect(unexpected.isEmpty, "\(unexpected.map(\.message))")
        return issues.isEmpty
    }
    #endif
}
