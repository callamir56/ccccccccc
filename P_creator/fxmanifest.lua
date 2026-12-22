--FIX CREATE Team DevKarimi

fx_version 'cerulean'
game 'gta5'

mysql_option 'return_callback_errors'



ui_page 'html/index.html'

files {
    'html/index.html',
    'html/style.css',
    'html/script.js',
    'html/img/*.png',
    'html/fonts/*.woff2',
    'html/fonts/OFL.txt'
}

shared_script 'config.lua'

client_script 'client/main.lua'

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/main.lua'
}

dependencies {
    'oxmysql',
    'skinchanger'
}
