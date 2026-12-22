fx_version 'cerulean'
game 'gta5'

-- Make oxmysql report SQL errors to our callback (result, error) instead
-- of only logging them and never calling back.
mysql_option 'return_callback_errors'



ui_page 'html/index.html'

files {
    'html/index.html',
    'html/style.css',
    'html/script.js',
    'html/img/*.png',
    'html/img/registration-characters.png',
    'html/img/persian-vice-logo.png'
}

shared_script 'config.lua'

client_script 'client/main.lua'

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/main.lua'
}

dependencies {
    'oxmysql',
    'P_creator'
}

