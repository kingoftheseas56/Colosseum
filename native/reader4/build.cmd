@echo off
setlocal
rem Native Reader4 module for Windows.
rem Inputs: patched PlutoBook 0.21 static build root, matching Qt SDK, fontconfig directory.
if "%~3"=="" exit /b 2
if not defined VSCMD_VER call "%ProgramFiles%\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars64.bat" >nul || exit /b 1
set "PB=%~f1"
set "Q=%~f2"
set "FONTS=%~f3"
set "PATH=%Q%\bin;%PATH%"
set "HERE=%~dp0"
set "OUT=%HERE%..\build-msvc"
if not exist "%OUT%" mkdir "%OUT%" || exit /b 1
cd /d "%OUT%" || exit /b 1
if not exist Reader4 mkdir Reader4
moc -I"%Q%\include" -I"%Q%\include\QtQml" -I"%Q%\include\QtCore" "%HERE%ReaderPlugin.cpp" -o ReaderPlugin.moc || exit /b 1
set B=%PB%\build
set SP=%B%\subprojects
set LIBS="%B%\libplutobook.a" "%SP%\cairo-1.18.4\src\libcairo.a" ^
 "%SP%\pixman-0.43.4\pixman\libpixman-1.a" "%SP%\pixman-0.43.4\pixman\libpixman-sse2.a" "%SP%\pixman-0.43.4\pixman\libpixman-ssse3.a" "%SP%\pixman-0.43.4\pixman\libpixman-mmx.a" ^
 "%SP%\fontconfig-2.18.3\libfontconfig.a" "%SP%\freetype-2.15.0\libfreetype.a" "%SP%\harfbuzz-13.0.1\src\libharfbuzz.a" ^
 "%SP%\icu\source\i18n\libicuin.a" "%SP%\icu\source\common\libicuuc.a" "%SP%\icu\source\stubdata\libicudt.a" ^
 "%SP%\expat-2.8.5\libexpat.a" "%SP%\libpng-1.6.55\libpng16.a" "%SP%\zlib-1.3.2\libz.a" ^
 "%SP%\glib-2.86.1\gobject\libgobject-2.0.a" "%SP%\glib-2.86.1\glib\libglib-2.0.a" "%SP%\glib-2.86.1\glib\libcharset\libcharset.a" "%SP%\glib-2.86.1\glib\gnulib\libgnulib.a" ^
 "%SP%\libffi-3.5.2\src\libffi.a" "%SP%\pcre2-10.44\libpcre2-8.a" "%SP%\proxy-libintl\libintl.a"

cl /nologo /utf-8 /LD /MP3 /O2 /Zc:__cplusplus /std:c++20 /MD /EHsc /permissive- /DNDEBUG /DQT_NO_DEBUG /DNOMINMAX /DUNICODE /D_UNICODE ^
   /DPLUTOBOOK_BUILD_STATIC /DCAIRO_WIN32_STATIC_BUILD /DU_STATIC_IMPLEMENTATION ^
   /I"%HERE%third_party\lexicon" /I"%PB%\subprojects\icu\source\common" /I"%PB%\include" /I"%PB%\build\include" /I"%HERE%third_party\spindle" /I"%HERE%..\third_party\miniz" /I"%OUT%" ^
   /I"%Q%\include" /I"%Q%\include\QtCore" /I"%Q%\include\QtGui" /I"%Q%\include\QtQml" /I"%Q%\include\QtQuick" /I"%Q%\include\QtXml" ^
   "%HERE%ReaderPlugin.cpp" "%HERE%third_party\lexicon\stardict.cpp" "%HERE%third_party\lexicon\lemma_std.cpp" ^
   "%HERE%third_party\spindle\core\Search.cpp" "%HERE%third_party\spindle\core\ChapterText.cpp" "%HERE%third_party\spindle\core\BlockIndex.cpp" ^
   "%HERE%third_party\spindle\epub\EpubBook.cpp" "%HERE%third_party\spindle\epub\PathUtil.cpp" "%HERE%third_party\spindle\epub\ZipArchive.cpp" ^
   "%HERE%..\third_party\miniz\miniz.c" ^
   /Fe:Reader4\ReaderPlugin.dll ^
   /link  /LIBPATH:"%Q%\lib" Qt6Concurrent.lib Qt6Core.lib Qt6Gui.lib Qt6Qml.lib Qt6Quick.lib Qt6Xml.lib ^
   /EXPORT:plutobook_create /EXPORT:plutobook_destroy /EXPORT:plutobook_load_html /EXPORT:plutobook_get_page_count ^
   /EXPORT:plutobook_image_canvas_create /EXPORT:plutobook_canvas_destroy /EXPORT:plutobook_canvas_scale ^
   /EXPORT:plutobook_render_page /EXPORT:plutobook_canvas_flush /EXPORT:plutobook_image_canvas_get_data /EXPORT:plutobook_image_canvas_get_stride ^
   %LIBS% ^
   user32.lib gdi32.lib msimg32.lib ole32.lib shell32.lib advapi32.lib ws2_32.lib dwrite.lib d2d1.lib windowscodecs.lib crypt32.lib bcrypt.lib || exit /b 1

copy /y "%HERE%qmldir" Reader4\ >nul || exit /b 1
call "%HERE%deploy-paper.cmd" "%Q%" || exit /b 1
if not exist Reader4\icu mkdir Reader4\icu
copy /y "%PB%\subprojects\icu\source\data\in\icudt78l.dat" Reader4\icu\ >nul || exit /b 1
xcopy /e /i /q /y "%FONTS%" Reader4\fontconfig >nul || exit /b 1
if not exist Reader4\english.ifo python "%HERE%wordnet.py" Reader4 || exit /b 1
echo READER4 MODULE OK
