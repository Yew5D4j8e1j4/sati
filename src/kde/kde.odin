package kde

// Clean namespaced KDE / Breeze widget kit (`import kde "sati:kde"`).
// Re-exports Sati's Breeze widgets without the `kde_` / `KDE_` prefix so apps
// can use `kde.button(...)`, `kde.slider(...)`, `kde.Style`, etc. while existing
// `sati.kde_*` call sites remain 100% backwards-compatible.

import sati ".."

Palette               :: sati.KDE_Palette
Style                 :: sati.KDE_Style
Check_State           :: sati.KDE_Check_State
Button_Config         :: sati.KDE_Button_Config
Tool_Button_Config    :: sati.KDE_Tool_Button_Config
Tool_Popup_Mode       :: sati.KDE_Tool_Popup_Mode
Progress_Config       :: sati.KDE_Progress_Config
Slider_Config         :: sati.KDE_Slider_Config
Spin_Config           :: sati.KDE_Spin_Config
Date                  :: sati.KDE_Date
Time                  :: sati.KDE_Time
Date_Popup            :: sati.KDE_Date_Popup
Shortcut_Recorder     :: sati.KDE_Shortcut_Recorder

reference_palette     :: sati.kde_reference_palette
text                  :: sati.kde_text
icon                  :: sati.kde_icon
button                :: sati.kde_button
tool_button           :: sati.kde_tool_button
check                 :: sati.kde_check
radio                 :: sati.kde_radio
radio_group           :: sati.kde_radio_group
field                 :: sati.kde_field
progress              :: sati.kde_progress
slider                :: sati.kde_slider
dial                  :: sati.kde_dial
tabs                  :: sati.kde_tabs
spin_box              :: sati.kde_spin_box
double_spin_box       :: sati.kde_double_spin_box
date_combo            :: sati.kde_date_combo
menu_bar              :: sati.kde_menu_bar
