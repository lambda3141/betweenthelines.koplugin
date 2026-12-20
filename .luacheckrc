std = "luajit"

read_globals = {
    "G_reader_settings",
}

max_line_length = false

ignore = {
    "212/self",
    "212/_.*",
}

files["tests/*.lua"] = {
    allow_defined_top = true,
    globals = {
        "G_reader_settings",
    },
}

files["tests/**/*.lua"] = {
    allow_defined_top = true,
    globals = {
        "G_reader_settings",
    },
}
