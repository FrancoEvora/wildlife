import XCTest
final class AssessmentTests: XCTestCase {
    func testAssessmentCreatesPlanAndStartsWorkout() throws {
        let app = XCUIApplication()
        app.launch()
        let name = app.textFields["assessment-name"]
        XCTAssertTrue(name.waitForExistence(timeout:30))
        name.tap(); name.typeText("Teste")
        let age = app.textFields["assessment-age"]
        age.tap(); age.typeText(XCUIKeyboardKey.delete.rawValue + "40")
        if app.buttons["assessment-keyboard-done"].exists { app.buttons["assessment-keyboard-done"].tap() }
        func tap(_ id:String) {
            let button = app.buttons[id]
            for _ in 0..<5 { if button.isHittable { break }; app.swipeUp() }
            XCTAssertTrue(button.isHittable,"Botão acessível: \(id)"); button.tap()
        }
        tap("assessment-next")
        tap("assessment-next")
        tap("restriction-no")
        tap("alarm-no")
        tap("assessment-next")
        XCTAssertTrue(app.descendants(matching:.any)["assessment-ready"].waitForExistence(timeout:10))
        XCTAssertTrue(app.staticTexts["A · Corpo inteiro"].exists)
        let plan = XCTAttachment(screenshot:app.screenshot()); plan.name = "Ficha pronta pela Arisa"; plan.lifetime = .keepAlways; add(plan)
        tap("assessment-start")
        let start = app.buttons["Começar treino"]
        XCTAssertTrue(start.waitForExistence(timeout:10))
        for _ in 0..<4 { if start.isHittable { break }; app.swipeUp() }
        start.tap()
        XCTAssertTrue(app.buttons["Salvar e sair"].waitForExistence(timeout:10))
        let active = XCTAttachment(screenshot:app.screenshot()); active.name = "Primeiro treino iniciado"; active.lifetime = .keepAlways; add(active)
        app.buttons["Salvar e sair"].tap()
        app.terminate(); app.launch()
        XCTAssertTrue(app.buttons["Continuar treino"].waitForExistence(timeout:15))
    }
}
