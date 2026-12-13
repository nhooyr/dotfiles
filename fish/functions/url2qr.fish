function url2qr --wraps "qrencode -t SVG -l Q"
    qrencode -t SVG -l Q $argv
end
