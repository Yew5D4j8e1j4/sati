#!/usr/bin/env python3
"""Capture client pixels using the original Qt showcase with a capture timer."""

import argparse
import os
from pathlib import Path
import subprocess
import tempfile


CAPTURE_CODE = r'''
    if (argc != 2) return 2;
    qInstallMessageHandler([](QtMsgType, const QMessageLogContext &, const QString &message) {
        std::fprintf(stderr, "%s\n", qPrintable(message));
    });
    qInfo() << "Qt" << qVersion() << "platform" << app.platformName()
            << "style" << app.style()->objectName()
            << "theme" << QIcon::themeName() << "fallback" << QIcon::fallbackThemeName()
            << "locale" << QLocale().name() << "font" << app.font()
            << "scale" << window.devicePixelRatio()
            << "active highlight" << app.palette().color(QPalette::Active, QPalette::Highlight).name()
            << "inactive highlight" << app.palette().color(QPalette::Inactive, QPalette::Highlight).name()
            << "text" << app.palette().color(QPalette::Active, QPalette::Text).name()
            << "date" << QDate::currentDate() << "drag distance" << app.startDragDistance();
    auto *model = qobject_cast<KPageWidgetModel *>(pages->model());
    if (!model || model->rowCount() != 6) return 3;
    int page = 0;
    QTimer timer;
    QObject::connect(&timer, &QTimer::timeout, &window, [&] {
        if (!window.grab().save(QString::fromLocal8Bit(argv[1]) + QString("/page-%1.png").arg(page))) {
            app.exit(1);
            return;
        }
        if (++page == model->rowCount()) {
            app.exit(0);
            return;
        }
        pages->setCurrentPage(model->item(model->index(page, 0)));
    });
    timer.start(350);
    return app.exec();
'''


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("showcase_source", type=Path, help="directory containing main.cpp and pages.cpp")
    parser.add_argument("output", type=Path)
    args = parser.parse_args()

    source = args.showcase_source.resolve()
    output = args.output.resolve()
    main_cpp = (source / "main.cpp").read_text()
    entry = "    return app.exec();"
    if main_cpp.count(entry) != 1:
        parser.error("expected one app.exec() return in the original showcase")
    output.mkdir(parents=True, exist_ok=False)

    flags = subprocess.check_output(["pkg-config", "--cflags", "--libs", "Qt6Widgets"], text=True).split()
    with tempfile.TemporaryDirectory(prefix="capture-qt-", dir=output.parent) as temp:
        cpp = Path(temp) / "capture.cpp"
        executable = Path(temp) / "capture"
        cpp.write_text(
            "#include <QAbstractItemModel>\n#include <QDebug>\n#include <QLocale>\n"
            "#include <QDate>\n#include <QStyle>\n#include <QTimer>\n#include <cstdio>\n"
            + main_cpp.replace(entry, CAPTURE_CODE, 1)
        )
        subprocess.run([
            os.environ.get("CXX", "g++"), "-std=c++17", "-fPIC", "-mno-direct-extern-access",
            "-I", str(source), "-I/usr/include/KF6/KWidgetsAddons", str(cpp), str(source / "pages.cpp"),
            *flags, "-lKF6WidgetsAddons", "-o", str(executable),
        ], check=True)
        result = subprocess.run([str(executable), str(output)], capture_output=True, text=True, timeout=30)
        (output / "reference.log").write_text(result.stdout + result.stderr)
        result.check_returncode()


if __name__ == "__main__":
    main()
