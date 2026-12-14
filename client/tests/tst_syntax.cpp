#include <QAbstractTextDocumentLayout>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QQuickWindow>
#include <QSignalSpy>
#include <QTest>
#include <QTextBlock>

#include "../src/emoteeditor.h"
#include "../syntax_highlight/highlighter.h"
#include "../syntax_highlight/palette.h"
#include "../syntax_highlight/tokenizer.h"

using namespace syntax;

class SyntaxTest : public QObject {
  Q_OBJECT

 private slots:
  void languages() {
    struct Example {
      const char* label;
      const char* token;
      Kind kind = Kind::Keyword;
    };
    const Example examples[] = {{"C", "return", Kind::Control},
                                {"C++", "namespace"},
                                {"c#", "using", Kind::Control},
                                {"rs", "fn"},
                                {"golang", "func"},
                                {"zig", "pub"},
                                {"py", "def"},
                                {"java", "package"},
                                {"kt", "fun"},
                                {"swift", "guard", Kind::Control},
                                {"dart", "mixin"},
                                {"js", "const"},
                                {"ts", "interface"},
                                {"html", "<div"},
                                {"xml", "<entry"},
                                {"css", "@media"},
                                {"php", "echo"},
                                {"sh", "fi", Kind::Control},
                                {"ps1", "Foreach", Kind::Control},
                                {"lua", "local"},
                                {"rb", "unless", Kind::Control},
                                {"json", "true", Kind::Constant},
                                {"yml", "yes", Kind::Constant},
                                {"sql", "SeLeCt"},
                                {"qml", "property"}};
    for (const auto& example : examples) {
      auto* rules = lookup(example.label);
      QVERIFY2(rules, example.label);
      const QString token(example.token);
      const auto line = tokenize(*rules, token, -1);
      if (rules->markup) {
        QCOMPARE(line.spans.size(), 2);
        QCOMPARE(line.spans.front().kind, Kind::TagPunctuation);
        QCOMPARE(line.spans.last().kind, example.kind);
        continue;
      }
      QCOMPARE(line.spans.size(), 1);
      QCOMPARE(line.spans.first().kind, example.kind);
      QCOMPARE(line.spans.first().length, token.size());
    }
    QCOMPARE(lookup("CPP"), lookup("cplusplus"));
    QCOMPARE(lookup("PYTHON3"), lookup("py"));
    QVERIFY(lookup("ts")->words.contains("const"));
    QVERIFY(!lookup("js")->words.contains("interface"));
    QVERIFY(!lookup(""));
    QVERIFY(!lookup("../python"));
  }

  void multiline() {
    auto line = tokenize(*lookup("cpp"), u"/* \"foo\"", -1);
    QVERIFY(line.state > 0);
    line = tokenize(*lookup("cpp"), u"*/ return 0x10; // ok", line.state);
    QCOMPARE(line.state, 0);
    QCOMPARE(line.spans.size(), 4);
    QCOMPARE(line.spans[0].kind, Kind::Comment);
    QCOMPARE(line.spans[1].kind, Kind::Control);
    QCOMPARE(line.spans[2].length, 4);
    QCOMPARE(line.spans[3].kind, Kind::Comment);
    line = tokenize(*lookup("py"), u"'''# hello", -1);
    line = tokenize(*lookup("py"), u"''' def foo():", line.state);
    QCOMPARE(line.state, 0);
    QCOMPARE(line.spans[0].kind, Kind::String);
    QCOMPARE(line.spans[2].kind, Kind::Function);
    line = tokenize(*lookup("html"), u"<div title=\"a", -1);
    line = tokenize(*lookup("html"), u">b\">plain text</div>", line.state);
    QCOMPARE(line.state, 0);
    QCOMPARE(line.spans[0].length, 3);
    QCOMPARE(line.spans.at(2).start, 14);
    line = tokenize(*lookup("json"), u"{\"key\": \"😀\\\"//\", \"n\": 1.5e-2}",
                    -1);
    QCOMPARE(line.spans.first().kind, Kind::Variable);
    QCOMPARE(line.spans[2].kind, Kind::String);
    QCOMPARE(line.spans[2].length, 8);
    QCOMPARE(line.spans.last().length, 6);
    line = tokenize(*lookup("lua"), u"local s = [[", -1);
    line = tokenize(*lookup("lua"), u"hello ]] return s", line.state);
    QCOMPARE(line.state, 0);
    QCOMPARE(line.spans.first().kind, Kind::String);
    QCOMPARE(line.spans[1].kind, Kind::Control);
    QCOMPARE(line.spans.last().kind, Kind::Variable);
  }

  void darkPlusColors() {
    const auto line = tokenize(
        *lookup("python"),
        u"if ready == True: return greet(User, 'hello', 42) # test", -1);
    const QList<QRgb> expected{0xc586c0, 0x9cdcfe, 0xd4d4d4, 0x569cd6,
                               0xd4d4d4, 0xc586c0, 0xdcdcaa, 0x4ec9b0,
                               0xce9178, 0xb5cea8, 0x6a9955};
    QCOMPARE(line.spans.size(), expected.size());
    for (int i = 0; i < expected.size(); ++i)
      QCOMPARE(color(line.spans[i].kind), QColor::fromRgb(expected[i]));
  }

  void codeBlock() {
    qmlRegisterType<EmoteEditor>("App.Ui", 1, 0, "EmoteEditor");
    qmlRegisterType<SyntaxHighlighter>("App.Ui", 1, 0, "SyntaxHighlighter");
    QQmlEngine engine;
    QQmlComponent component(&engine);
    component.setData(R"qml(
      import QtQuick
      CodeBlock {
        width: 360
        host: QtObject {
          property var terminal: ThemeDark {}
          property var violet: ThemeViolet {}
          property var oled: ThemeHighContrast {}
          property var theme: currentThemeKey === "highContrast" ? oled
                              : currentThemeKey === "violet" ? violet : terminal
          property bool useThemeCodeBackground: true
          property int codePixelSize: 12
          property color messageBubbleRim: "gray"
          property color messageBubbleFill: "black"
          property var selectionGlass: GlassPreferences { active: false; docked: false }
          property var activeSelection: null
          property string currentThemeKey: "terminal"
        }
        backdrop: null
        mobile: false
        language: "py"
        code: "def greet():\n    print('hello')\n\ngreet()"
      })qml",
                      QUrl::fromLocalFile(QFINDTESTDATA("../CodeBlock.qml"))
                          .resolved(QUrl("Test.qml")));
    QVERIFY2(component.isReady(), qPrintable(component.errorString()));
    QQuickWindow window;
    window.resize(360, 240);
    QScopedPointer<QObject> block(component.create());
    QVERIFY2(block, qPrintable(component.errorString()));
    auto* item = qobject_cast<QQuickItem*>(block.data());
    item->setParentItem(window.contentItem());
    auto* highlighter = item->findChild<SyntaxHighlighter*>();
    QVERIFY(highlighter);
    auto* document = highlighter->document();
    QVERIFY(document);
    window.show();
    const auto formats = [document] {
      return document->begin().layout()->formats();
    };
    QTRY_VERIFY(!formats().isEmpty());
    QCOMPARE(formats().first().format.foreground().color(), QColor("#569cd6"));
    QCOMPARE(block->property("color").value<QColor>(), QColor("#070707"));
    QCOMPARE(block->property("ink").value<QColor>(), QColor("#d4d4d4"));
    QCOMPARE(document->toPlainText(), block->property("code").toString());
    auto* editor = block->property("editor").value<QQuickItem*>();
    QVERIFY(editor);
    const auto numbersAligned = [editor, document] {
      int count = 0;
      for (auto* label : editor->parentItem()->childItems()) {
        const auto index = label->property("index");
        if (!index.isValid()) continue;
        const auto line = document->findBlockByNumber(index.toInt());
        if (!line.isValid()) return false;
        const auto rect = document->documentLayout()->blockBoundingRect(line);
        if (qAbs(label->y() - editor->y() - rect.top()) > 0.5) return false;
        ++count;
      }
      return count == document->blockCount();
    };
    QTRY_VERIFY(numbersAligned());
    auto* host = block->property("host").value<QObject*>();
    QVERIFY(host);
    const auto original = document->toPlainText();
    const auto initialHeight = editor->height();
    const auto initialGutter = editor->x();
    host->setProperty("codePixelSize", 20);
    QTRY_COMPARE(editor->property("font").value<QFont>().pixelSize(), 20);
    QTRY_VERIFY(editor->height() > initialHeight);
    QTRY_VERIFY(numbersAligned());
    QVERIFY(editor->x() > initialGutter);
    QCOMPARE(document->toPlainText(), original);
    QCOMPARE(formats().first().format.foreground().color(), QColor("#569cd6"));
    host->setProperty("codePixelSize", 10);
    QTRY_VERIFY(editor->height() < initialHeight);
    QTRY_VERIFY(numbersAligned());
    QVERIFY(editor->x() < initialGutter);
    host->setProperty("codePixelSize", 12);
    QTRY_COMPARE(editor->height(), initialHeight);
    QTRY_VERIFY(numbersAligned());
    const auto longCode = QString("print('") + QString(125, 'x') + "')\nreturn";
    block->setProperty("code", longCode);
    QSignalSpy copies(block.data(), SIGNAL(copyCode(QString)));
    QVERIFY(QTest::qWaitForWindowExposed(&window));
    QTRY_VERIFY(editor->property("lineCount").toInt() > 2);
    QCOMPARE(document->blockCount(), 2);
    QCOMPARE(document->toPlainText(), longCode);
    QTRY_VERIFY(numbersAligned());
    item->setWidth(230);
    QTRY_VERIFY(numbersAligned());
    item->setWidth(360);
    QTRY_VERIFY(numbersAligned());
    QTest::mousePress(&window, Qt::LeftButton, {}, {55, 50});
    QTest::mouseMove(&window, {110, 50});
    QTest::mouseMove(&window, {160, 50});
    QTest::mouseRelease(&window, Qt::LeftButton, {}, {160, 50});
    QVERIFY(!editor->property("selectedText").toString().isEmpty());
    QVERIFY(QMetaObject::invokeMethod(editor, "deselect"));
    QCOMPARE(copies.count(), 0);
    QTest::mouseClick(&window, Qt::LeftButton, {}, {342, 17});
    QCOMPARE(copies.count(), 1);
    QCOMPARE(copies.takeFirst().first().toString(), longCode);
    block->setProperty("mobile", true);
    QTRY_VERIFY(editor->property("lineCount").toInt() > 2);
    block->setProperty("code", original);
    QVERIFY(QMetaObject::invokeMethod(editor, "select", Q_ARG(int, 4),
                                      Q_ARG(int, 9)));
    QCOMPARE(editor->property("selectedText").toString(), "greet");
    QVariant selection;
    QVERIFY(QMetaObject::invokeMethod(editor, "copyText",
                                      Q_RETURN_ARG(QVariant, selection)));
    QCOMPARE(selection.toString(), "greet");
    const auto tokenColors = [document] {
      QList<QColor> colors;
      for (auto line = document->begin(); line.isValid(); line = line.next())
        for (const auto& range : line.layout()->formats())
          colors.append(range.format.foreground().color());
      return colors;
    };
    const auto terminalColors = tokenColors();
    QVERIFY(!terminalColors.isEmpty());
    host->setProperty("useThemeCodeBackground", false);
    QCOMPARE(block->property("color").value<QColor>(), QColor("#000000"));
    host->setProperty("useThemeCodeBackground", true);
    QCOMPARE(block->property("color").value<QColor>(), QColor("#070707"));
    host->setProperty("currentThemeKey", "violet");
    QCOMPARE(block->property("color").value<QColor>(), QColor("#120e1d"));
    QCOMPARE(block->property("ink").value<QColor>(), QColor("#d4d4d4"));
    QCOMPARE(tokenColors(), terminalColors);
    host->setProperty("useThemeCodeBackground", false);
    QCOMPARE(block->property("color").value<QColor>(), QColor("#000000"));
    host->setProperty("currentThemeKey", "highContrast");
    QCOMPARE(editor->property("selectedText").toString(), "greet");
    QCOMPARE(tokenColors(), terminalColors);
    QCOMPARE(block->property("ink").value<QColor>(), QColor("#d4d4d4"));
    host->setProperty("useThemeCodeBackground", true);
    QCOMPARE(block->property("color").value<QColor>(), QColor("#000000"));
    QCOMPARE(tokenColors(), terminalColors);
    host->setProperty("useThemeCodeBackground", false);
    host->setProperty("currentThemeKey", "terminal");
    block->setProperty("language", "unknown");
    QCOMPARE(block->property("color").value<QColor>(), QColor("#070707"));
    host->setProperty("currentThemeKey", "highContrast");
    QVERIFY(!highlighter->document());
    QVERIFY(formats().isEmpty());
    block->setProperty("language", "cpp");
    const auto code = QString("int x = 1; // 😀 <b>\n").repeated(11);
    block->setProperty("code", code);
    QCOMPARE(document->blockCount(), 7);
    QTRY_VERIFY(numbersAligned());
    QTRY_VERIFY(!formats().isEmpty());
    QCOMPARE(formats().first().format.foreground().color(), QColor("#4ec9b0"));
    QSignalSpy copied(block.data(), SIGNAL(copyCode(QString)));
    QVERIFY(QMetaObject::invokeMethod(block.data(), "copy"));
    QCOMPARE(copied.takeFirst().first().toString(), code);
    block->setProperty("expanded", true);
    QCOMPARE(document->toPlainText(), code);
    QTRY_VERIFY(numbersAligned());
    QVERIFY(!document->findBlockByNumber(9).layout()->formats().isEmpty());
    block->setProperty("code", QString("return ") + QString(4096, '0'));
    QVERIFY(formats().isEmpty());
    block->setProperty("code",
                       QString("int x;\n").repeated(8) + QString(65536, 'x'));
    block->setProperty("expanded", true);
    QVERIFY(formats().isEmpty());
  }
};

QTEST_MAIN(SyntaxTest)
#include "tst_syntax.moc"
