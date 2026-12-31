fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'gk_TaxiJob'
author 'gk_Reon'
description 'Taxi job with a server-side fare meter for QBCore / QBox'
version '1.0.0'

shared_scripts {
  '@ox_lib/init.lua',
  'config.lua',
  'shared/locale.lua',
  'shared/fare.lua',
  'locales/*.lua',
  'bridge/framework.lua',
}

server_script 'server/main.lua'

client_scripts {
  'bridge/vehicle.lua',
  'bridge/radial.lua',
  'client/main.lua',
}

ui_page 'web/index.html'
files { 'web/index.html', 'web/style.css', 'web/app.js' }

dependencies { '/onesync', 'ox_lib' }
