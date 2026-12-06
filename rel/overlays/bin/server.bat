call "%~dp0\migrate.bat" || exit /b
set PHX_SERVER=true
call "%~dp0\uform" start
