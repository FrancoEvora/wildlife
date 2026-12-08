import XCTest
final class AssessmentTests: XCTestCase {
    func testAssessmentCreatesPlanAndStartsWorkout() throws {
        let app = XCUIApplication()
        app.launch()
        let name = app.textFields["assessment-name"]
        XCTAssertTrue(name.waitForExistence(timeout:30))
        name.tap(); name.typeText("Teste")
        app.buttons["assessment-keyboard-done"].tap()
        let age = app.textFields["assessment-age"]
        age.tap(); age.typeText("40")
        if app.buttons["assessment-keyboard-done"].exists { app.buttons["assessment-keyboard-done"].tap() }
        func tap(_ id:String) {
            let button = app.buttons[id]
            for _ in 0..<5 { if button.isHittable { break }; app.swipeUp() }
            XCTAssertTrue(button.isHittable,"Botão acessível: \(id)"); button.tap()
        }
        tap("assessment-next")
        tap("assessment-technogym")
        tap("gym-photo-guide")
        XCTAssertTrue(app.images["Foto do Chest Incline da sua academia"].waitForExistence(timeout:10))
        let machine = XCTAttachment(screenshot:app.screenshot()); machine.name = "Chest Incline da academia"; machine.lifetime = .keepAlways; add(machine)
        app.buttons["Fechar"].tap()
        tap("gym-tg-legpress")
        tap("gym-tg-row")
        tap("gym-tg-legcurl")
        tap("gym-tg-shoulder")
        let ready = app.descendants(matching:.any)["gym-ready"]
        for _ in 0..<3 { if ready.exists { break }; app.swipeUp() }
        XCTAssertTrue(ready.exists)
        tap("assessment-next")
        tap("cardio-choice-bike")
        tap("cardio-choice-walk")
        tap("assessment-next")
        tap("restriction-no")
        tap("alarm-no")
        tap("assessment-next")
        XCTAssertTrue(app.descendants(matching:.any)["assessment-ready"].waitForExistence(timeout:10))
        XCTAssertTrue(app.staticTexts["A · Superiores"].exists)
        XCTAssertTrue(app.staticTexts["Chest Incline · Supino inclinado"].exists)
        let plan = XCTAttachment(screenshot:app.screenshot()); plan.name = "Ficha pronta pela Arisa"; plan.lifetime = .keepAlways; add(plan)
        tap("assessment-start")
        let start = app.buttons["Começar treino"]
        XCTAssertTrue(start.waitForExistence(timeout:10))
        for _ in 0..<4 { if start.isHittable { break }; app.swipeUp() }
        start.tap()
        XCTAssertTrue(app.buttons["Salvar e sair"].waitForExistence(timeout:10))
        XCTAssertTrue(app.staticTexts["guided-target"].waitForExistence(timeout:10))
        XCTAssertEqual(app.staticTexts["guided-target"].label,"Faça 8 repetições")
        XCTAssertEqual(app.staticTexts["guided-exercise"].label,"Chest Incline · Supino inclinado")
        let active = XCTAttachment(screenshot:app.screenshot()); active.name = "Primeiro treino iniciado"; active.lifetime = .keepAlways; add(active)
        tap("guided-record")
        let load = app.textFields["guided-load"]
        XCTAssertTrue(load.waitForExistence(timeout:10))
        XCTAssertFalse(app.buttons["guided-confirm"].isEnabled)
        load.tap(); load.typeText("20")
        app.buttons["guided-keyboard-done"].tap()
        tap("guided-confirm")
        XCTAssertTrue(app.staticTexts["guided-position"].waitForExistence(timeout:10))
        XCTAssertTrue(app.staticTexts["guided-position"].label.contains("Série 2 de 2"))
        let recorded = XCTAttachment(screenshot:app.screenshot()); recorded.name = "Série registrada e descanso"; recorded.lifetime = .keepAlways; add(recorded)
        app.buttons["Salvar e sair"].tap()
        app.terminate(); app.launch()
        XCTAssertTrue(app.buttons["Continuar treino"].waitForExistence(timeout:15))
        app.buttons["Continuar treino"].tap()
        XCTAssertTrue(app.staticTexts["guided-position"].waitForExistence(timeout:10))
        XCTAssertTrue(app.staticTexts["guided-position"].label.contains("Série 2 de 2"))
        let settings = app.buttons["workout-pulse-settings"]
        for _ in 0..<6 { if settings.isHittable { break }; app.swipeDown() }
        XCTAssertTrue(settings.isHittable)
        XCTAssertTrue(app.staticTexts["pulse-empty"].exists)
        XCTAssertFalse(app.staticTexts["pulse-value"].exists)
        settings.tap()
        XCTAssertTrue(app.buttons["health-authorize"].waitForExistence(timeout:10))
        for _ in 0..<3 { if app.staticTexts["health-instructions"].exists { break }; app.swipeUp() }
        XCTAssertTrue(app.staticTexts["health-instructions"].exists)
        tap("health-signing-help")
        XCTAssertTrue(app.staticTexts["health-signing-title"].waitForExistence(timeout:10))
        let signing = XCTAttachment(screenshot:app.screenshot()); signing.name = "Diagnóstico de assinatura HealthKit"; signing.lifetime = .keepAlways; add(signing)
        app.navigationBars.buttons.element(boundBy:0).tap()
        let pulse = XCTAttachment(screenshot:app.screenshot()); pulse.name = "Pulsação pelo Saúde sem aplicativo no Watch"; pulse.lifetime = .keepAlways; add(pulse)
        app.navigationBars.buttons.element(boundBy:0).tap()
        tap("Concluir e salvar treino")
        tap("Salvar treino")
        tap("today-cardio")
        tap("cardio-prepare")
        tap("cardio-start")
        XCTAssertTrue(app.staticTexts["cardio-timer"].waitForExistence(timeout:10))
        XCTAssertTrue(app.staticTexts["cardio-phase"].label.contains("Aquecimento"))
        tap("cardio-pause")
        XCTAssertEqual(app.staticTexts["cardio-phase"].label,"Cronômetro pausado")
        let aerobic = XCTAttachment(screenshot:app.screenshot()); aerobic.name = "Bike indoor com cronômetro e fases"; aerobic.lifetime = .keepAlways; add(aerobic)
        app.buttons["Salvar e sair"].tap()
        app.terminate(); app.launch()
        tap("today-cardio")
        tap("cardio-resume-session")
        XCTAssertEqual(app.staticTexts["cardio-phase"].label,"Cronômetro pausado")
        tap("cardio-finish")
        XCTAssertTrue(app.staticTexts["cardio-recorded-time"].waitForExistence(timeout:10))
        tap("cardio-save")
        XCTAssertTrue(app.staticTexts["cardio-weekly"].waitForExistence(timeout:10))
        XCTAssertFalse(app.buttons["cardio-resume-session"].exists)
    }
}
