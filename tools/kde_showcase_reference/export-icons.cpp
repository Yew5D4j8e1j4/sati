// Uses exactly the icon lookup and Breeze style of the Qt comparison showcase.
#include <QApplication>
#include <QDir>
#include <QFile>
#include <QFontDatabase>
#include <QTextStream>
#include <QIcon>
#include <QImage>
#include <QPainter>
#include <KLed>
#include <QPixmap>
#include <QStyle>
#include <QStyleFactory>
#include <cstdio>
#include <fontconfig/fontconfig.h>

static bool exportFonts(const QDir &output)
{
    QFile file(output.filePath("fonts.tsv"));
    if (!file.open(QIODevice::WriteOnly | QIODevice::Text))
        return false;
    QTextStream table(&file);
    for (int i = 0; i < QFontDatabase::WritingSystemsCount; ++i) {
        const auto system = static_cast<QFontDatabase::WritingSystem>(i);
        table << "system\t" << i << '\t' << QFontDatabase::writingSystemName(system)
              << '\t' << QFontDatabase::writingSystemSample(system) << '\n';
    }
    const auto families = QFontDatabase::families();
    for (const auto &family : families) {
        table << "family\t" << family;
        for (auto system : QFontDatabase::writingSystems(family))
            table << '\t' << int(system);
        table << '\n';
        for (const auto &style : QFontDatabase::styles(family)) {
            const auto familyName = family.toUtf8();
            const auto styleName = style.toUtf8();
            auto *pattern = FcPatternCreate();
            if (!pattern)
                return false;
            FcPatternAddString(pattern, FC_FAMILY, reinterpret_cast<const FcChar8 *>(familyName.constData()));
            FcPatternAddString(pattern, FC_STYLE, reinterpret_cast<const FcChar8 *>(styleName.constData()));
            FcConfigSubstitute(nullptr, pattern, FcMatchPattern);
            FcDefaultSubstitute(pattern);
            FcResult result;
            auto *match = FcFontMatch(nullptr, pattern, &result);
            FcPatternDestroy(pattern);
            FcChar8 *path = nullptr;
            int face = 0;
            if (match) {
                FcPatternGetString(match, FC_FILE, 0, &path);
                FcPatternGetInteger(match, FC_INDEX, 0, &face);
            }
            table << "indexed-style\t" << style << '\t' << (path
                ? QString::fromUtf8(reinterpret_cast<const char *>(path)) : QString()) << '\t' << face;
            if (match)
                FcPatternDestroy(match);
            for (int size : QFontDatabase::pointSizes(family, style))
                table << '\t' << size;
            table << '\n';
        }
    }
    table.flush();
    return table.status() == QTextStream::Ok && file.flush();
}

int main(int argc, char **argv)
{
    QApplication app(argc, argv);
    if (argc < 2 || argc > 3 || !QDir().mkpath(QString::fromLocal8Bit(argv[1]))) {
        std::fprintf(stderr, "Usage: export-kde-icons OUTPUT_DIRECTORY [THEME]\n");
        return 1;
    }
    auto *style = QStyleFactory::create("Breeze");
    if (!style) {
        std::fprintf(stderr, "The Qt 6 Breeze style plugin was not found.\n");
        return 1;
    }
    app.setStyle(style);
    QIcon::setFallbackThemeName("breeze");
    if (argc == 3)
        QIcon::setThemeName(QString::fromLocal8Bit(argv[2]));
    const QDir output(QString::fromLocal8Bit(argv[1]));
    const struct {
        const char *name;
        int size;
    } icons[] = {
        {"preferences-desktop-mouse", 32}, {"accessories-text-editor", 32},
        {"view-list-details", 32}, {"dialog-information", 32},
        {"view-split-left-right", 32}, {"preferences-desktop-theme", 32},
        {"list-add", 16}, {"configure", 16}, {"format-text-bold", 16}, {"edit-undo", 16},
        {"format-text-bold", 22}, {"edit-undo", 22},
        {"document-open", 16}, {"color-management", 16}, {"preferences-desktop-font", 16},
        {"edit-rename", 16}, {"dialog-question", 16}, {"dialog-warning", 22}, {"folder", 16},
        {"text-x-generic", 16}, {"edit-find", 16},
        {"list-remove", 16}, {"arrow-up", 16}, {"arrow-down", 16},
    };
    for (const auto &icon : icons) {
        const auto image = QIcon::fromTheme(icon.name).pixmap(QSize(icon.size, icon.size), 1);
        const auto name = QString("%1-%2.png").arg(QString::fromLatin1(icon.name)).arg(icon.size);
        if (image.isNull() || !image.save(output.filePath(name))) {
            std::fprintf(stderr, "Could not export %s\n", icon.name);
            return 1;
        }
    }
    const struct {
        QStyle::StandardPixmap pixmap;
        const char *name;
        int size;
    } standardIcons[] = {
        {QStyle::SP_DialogOkButton, "dialog-ok-16.png", 16},
        {QStyle::SP_DialogCancelButton, "dialog-cancel-16.png", 16},
        {QStyle::SP_DialogCloseButton, "dialog-close-16.png", 16},
        {QStyle::SP_LineEditClearButton, "line-edit-clear-16.png", 16},
        {QStyle::SP_MessageBoxQuestion, "message-box-question-64.png", 64},
    };
    for (const auto &icon : standardIcons) {
        if (!style->standardIcon(icon.pixmap).pixmap(icon.size, icon.size).save(output.filePath(icon.name))) {
            std::fprintf(stderr, "Could not export %s\n", icon.name);
            return 1;
        }
    }
    // QColorPicker::createColorsPixmap in Qt 6.12.1.
    QImage plane(220, 200, QImage::Format_RGB32);
    for (int y = 0; y < plane.height(); ++y) {
        for (int x = 0; x < plane.width(); ++x) {
            const int hue = qBound(0, 360 - x * 360 / (plane.width() - 1), 359);
            const int saturation = 255 - y * 255 / (plane.height() - 1);
            plane.setPixel(x, y, QColor::fromHsv(hue, saturation, 200).rgb());
        }
    }
    if (!plane.save(output.filePath("color-plane.png")))
        return 1;
    // KRatingPainter uses the themed unrated icon and a 50%-grayscale
    // transformation of the rated icon for the range preview on hover.
    auto star = QIcon::fromTheme("rating").pixmap(QSize(22, 22), 1).toImage().convertToFormat(QImage::Format_ARGB32);
    auto empty = QIcon::fromTheme("rating-unrated").pixmap(QSize(22, 22), 1);
    if (!star.save(output.filePath("rating-22.png")) ||
        !empty.save(output.filePath("rating-unrated-22.png")))
        return 1;
    for (int y = 0; y < star.height(); ++y) {
        auto *row = reinterpret_cast<QRgb *>(star.scanLine(y));
        for (int x = 0; x < star.width(); ++x) {
            const auto p = row[x];
            const int gray = 127 * qGray(p);
            row[x] = qRgba((gray + 128 * qRed(p)) >> 8, (gray + 128 * qGreen(p)) >> 8,
                           (gray + 128 * qBlue(p)) >> 8, qAlpha(p));
        }
    }
    if (!star.save(output.filePath("rating-preview-22.png")))
        return 1;
    KLed led(QColor(QStringLiteral("forestgreen")));
    led.resize(16, 16);
    for (const bool running : {false, true}) {
        led.setState(running ? KLed::On : KLed::Off);
        QPixmap image(16, 16);
        image.fill(Qt::transparent);
        led.render(&image, QPoint(), QRegion(), QWidget::DrawChildren);
        if (!image.save(output.filePath(running ? "led-on.png" : "led-off.png")))
            return 1;
    }
    // KBusyIndicatorWidget rotates this icon about its center over two seconds.
    const auto busy = QIcon::fromTheme(QStringLiteral("view-refresh"));
    if (busy.isNull())
        return 1;
    for (int i = 0; i < 60; ++i) {
        QPixmap image(16, 16);
        image.fill(Qt::transparent);
        QPainter painter(&image);
        painter.setRenderHint(QPainter::SmoothPixmapTransform);
        painter.translate(8, 8);
        painter.rotate(i * 6);
        painter.translate(-8, -8);
        busy.paint(&painter, QRect(0, 0, 16, 16));
        painter.end();
        if (!image.save(output.filePath(QStringLiteral("busy-%1.png").arg(i))))
            return 1;
    }
    if (!exportFonts(output)) {
        std::fprintf(stderr, "Could not export the Qt font catalog.\n");
        return 1;
    }
    return 0;
}
