#include "../shell/src/phones.h"
#include <QFile>
#include <QSignalSpy>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QtTest>

using namespace Qt::StringLiterals;

// The desktop's side only, with tests/phones-pretend.sh in the program's place. The program has tests of its own in phone/tests.
class TestPhones : public QObject {
    Q_OBJECT
    QTemporaryDir m_dir;
    QString heard() const { QFile f(m_dir.filePath(u"heard"_s)); return f.open(QIODevice::ReadOnly) ? QString::fromUtf8(f.readAll()) : QString(); }

private Q_SLOTS:
    void initTestCase()
    {
        QStandardPaths::setTestModeEnabled(true);
        qputenv("BMC_PHONE", SHELL_QML "/../../tests/phones-pretend.sh");
        qputenv("PRETEND_DIR", m_dir.path().toUtf8());
    }
    void sleepsUntilNeeded()
    {
        Phones p;
        p.set(u"Lap"_s, u"/tmp"_s, false, false);
        QTest::qWait(300);
        QVERIFY(heard().isEmpty());
        QSignalSpy asked(&p, &Phones::questionChanged), sent(&p, &Phones::sent);
        p.look(true);
        QTRY_COMPARE(p.near().size(), 1);
        QVERIFY(heard().contains(u"\"name\":\"Lap\""_s));
        QTRY_COMPARE(p.question()[u"who"_s].toString(), u"Pixel"_s);
        p.answer(u"q1"_s, true);
        QVERIFY(p.question().isEmpty());
        QTRY_VERIFY(heard().contains(u"\"yes\":true"_s));

        p.send(u"A"_s, {}, u"  "_s);
        p.send(u"A"_s, {u"/x"_s}, u"words"_s);
        QTRY_VERIFY(p.moving());
        QVERIFY(!heard().contains(u"words"_s));
        p.forget(u"m1"_s);
        QCOMPARE(p.moves().size(), 1);          // not while it is going
        p.look(false);
        QTest::qWait(4300);
        QVERIFY(!heard().contains(u"\nend\n"_s));   // nor does the program stop then
        p.stop(u"m1"_s);
        QTRY_COMPARE(sent.size(), 1);
        p.forget(u"m1"_s);
        QVERIFY(p.moves().isEmpty());
        QTRY_VERIFY_WITH_TIMEOUT(heard().contains(u"\nend\n"_s), 6000);
    }
    void comesBackAfterAFall()
    {
        Phones p;
        p.useCamera(true);
        QTRY_VERIFY(p.camera()[u"on"_s].toBool());
        p.send(u"A"_s, {u"/x"_s});
        QTRY_VERIFY(p.moving());
        QFile::remove(m_dir.filePath(u"heard"_s));
        p.knock();                               // the script falls over
        QTRY_VERIFY(!p.moving());
        QCOMPARE(p.moves().first().toMap()[u"why"_s].toString(), u"lost"_s);
        QVERIFY(!p.knocking());
        QTRY_VERIFY_WITH_TIMEOUT(p.camera()[u"on"_s].toBool(), 5000);
        QVERIFY(heard().contains(u"\"camera\""_s));
    }
};
QTEST_MAIN(TestPhones)
#include "test_phones.moc"
