fx_version 'cerulean'
game 'gta5'
name 'rsg-salvage'
author 'RexShack'
version '1.2.1'
repository 'https://github.com/Rexshack-FiveM/rsg-salvage'
description 'RSG underwater salvage job for FiveM for GTA V Enhanced: take a boat out, dive for wreckage with sonar and sell it at the dock'
shared_scripts { '@rsg-core/shared/locale.lua', '@rsg-core/shared/callback.lua', 'shared/config.lua', 'shared/locations.lua' }
client_scripts { 'client/main.lua' }
server_scripts { '@rsg-core/shared/economy.lua', '@rsg-core/shared/employment.lua', 'server/main.lua' }
ui_page 'html/index.html'
files { 'html/*', 'locales/*.json' }
dependencies { 'rsg-core' }
