let s:config_file = resolve(expand('<sfile>:p'))
if s:config_file !=# expand('<sfile>:p')
	execute 'source' fnameescape(s:config_file)
	finish
endif

lua vim.loader.enable()
lua vim.diagnostic.config({ signs = false })

" Git's editor inherits repository-local settings that should not follow us between buffers.
if exists('$GIT_INDEX_FILE')
	for s:name in systemlist(['git', 'rev-parse', '--local-env-vars'])
		call setenv(s:name, v:null)
	endfor
endif

let s:config_dir = fnamemodify(s:config_file, ':h')
call luaeval('vim.opt.runtimepath:prepend({vim.fn.escape(_A, ",")})', s:config_dir)
if v:vim_did_enter
	lua vim.loader.reset()
	silent doautocmd <nomodeline> User GitStatusStop
	for s:lua_file in globpath(escape(s:config_dir . '/lua', ','), '**/*.lua', 0, 1)
		let s:module = substitute(strpart(s:lua_file, strlen(s:config_dir) + 5)[:-5], '/', '.', 'g')
		call luaeval('(function(name) package.loaded[name] = nil end)(_A)', s:module)
		if s:module =~# '\.init$'
			call luaeval('(function(name) package.loaded[name] = nil end)(_A)', s:module[:-6])
		endif
	endfor
endif
lua require('vim._core.ui2').enable({ enable = true })
lua require('plugins')
lua require('lsp')

set notermguicolors
" Reload defaults without resetting existing filetype and window settings.
if v:vim_did_enter
	setglobal number
	setglobal tabstop=4
	setglobal shiftwidth=0
	setglobal textwidth=110
	setglobal foldmethod=indent
	setglobal foldlevel=999
	setglobal formatoptions-=t
else
	set number
	set tabstop=4
	set shiftwidth=0
	set textwidth=110
	set foldmethod=indent
	set foldlevel=999
	set formatoptions-=t
	colorscheme default
endif
set ignorecase
set smartcase
set laststatus=3
set noruler
set title
set titlestring=%{v:lua.require'dirali'.filename()}%(\ %M%)%a\ -\ nvim
set noshowcmd
setglobal statusline&
let &g:statusline = substitute(&g:statusline, '%f', "%{v:lua.require'dirali'.filename()}", '')
" File-watcher activity should not flash a busy symbol beside the Git prompt.
let &g:statusline = substitute(&g:statusline, "%{ &busy > 0 ? '[^']*' : '' }", '', 'g')
let s:vcs_statusline = "%{get(b:,'vcs_prompt','')}"
" Group Neovim's right-side fields so their leading space vanishes when empty.
let &g:statusline = ' ' . substitute(&g:statusline, '%=', '%=' . s:vcs_statusline . '%(', '') . '%) '
let g:gitcommit_summary_length = 80
set foldlevelstart=999
set shortmess+=I
set splitbelow
set splitright
nnoremap j gj
nnoremap k gk
xnoremap j gj
xnoremap k gk
nnoremap <C-h> <C-w>h
nnoremap <C-j> <C-w>j
nnoremap <C-k> <C-w>k
nnoremap <C-l> <C-w>l
tnoremap <C-]> <C-\><C-n>
nnoremap <C-e> <Cmd>execute 'normal!' (v:count1 * 2).'<C-e>'<CR>
nnoremap <C-y> <Cmd>execute 'normal!' (v:count1 * 2).'<C-y>'<CR>

set backup
set backupdir-=.
set undofile
set undolevels=99999
set undoreload=99999
nnoremap <Leader>u <Cmd>Undotree<CR>
nnoremap <M-u> <Cmd>execute 'earlier' v:count1.'f'<CR>

nnoremap <Leader>i <Cmd>Inspect<CR>
execute 'source' fnameescape(s:config_dir . '/highlights.vim')

function s:set_mode_highlight(check_record) abort
	let mode = mode(1)
	if a:check_record && reg_recording() !=# ''
		highlight ModeMsg ctermfg=4
	elseif mode =~# "^[vVsS\<C-v>\<C-s>]"
		highlight ModeMsg ctermfg=5
	elseif mode =~# '^R\|^ni[RV]'
		highlight ModeMsg ctermfg=6
	else
		highlight ModeMsg ctermfg=2
	endif
endfunction
call s:set_mode_highlight(v:true)

set listchars+=extends:>,precedes:<
nnoremap <Leader>. <Cmd>setlocal list!<CR>
xnoremap <Leader>. <Cmd>setlocal list!<CR>
nnoremap <Leader>, <Cmd>let &l:conceallevel = &l:conceallevel ? 0 : 2<CR>
highlight! link NonText Comment
highlight! link Folded Comment

set dictionary=/usr/share/dict/words
set spelllang=en_ca,en_us
function s:set_spell_highlight() abort
	let s:spell_visible = get(s:, 'spell_visible', 0)
	if s:spell_visible ==# 0
		highlight clear SpellBad
		highlight clear SpellCap
		highlight clear SpellRare
		highlight clear SpellLocal
	else
		set spell
		highlight SpellBad cterm=underline
		highlight SpellCap cterm=underline
		highlight SpellRare cterm=underline
		highlight SpellLocal cterm=underline
	endif
endfunction
call s:set_spell_highlight()
" Toggle spell via the highlight groups to keep it active for 'complete' kspell
function s:toggle_spell_visible() abort
	let s:spell_visible = !s:spell_visible
	call s:set_spell_highlight()
	echo 's:spell_visible =' s:spell_visible
endfunction
nnoremap <Leader>z <Cmd>call <SID>toggle_spell_visible()<CR>
xnoremap <Leader>z <Cmd>call <SID>toggle_spell_visible()<CR>
command Mkspell execute 'mkspell! ' . fnameescape(stdpath('data') . '/site/spell/en.utf-8.add')

" https://github.com/neovim/neovim/issues/39337
let g:termfeatures = get(g:, 'termfeatures', {})
let g:termfeatures.osc52 = v:false

nnoremap ; :
xnoremap ; :
nnoremap : ;
xnoremap : ;
nnoremap 0 ^
xnoremap 0 ^
nnoremap ^ 0
xnoremap ^ 0
nnoremap $ $l
xnoremap % o
inoremap <M-BS> <C-w>
cnoremap <M-BS> <C-w>
cnoremap <M-v> <C-r>"
cnoremap <M-f> \V
cnoremap <M-e> \v
nnoremap <Leader>s <Cmd>if <SID>is_config_file(expand('%:p')) \| silent update \| endif
				\ \| execute 'source' fnameescape($MYVIMRC) \| echo 'source' $MYVIMRC<CR>
nnoremap <Leader>c <Cmd>e $dotfiles/fish/config.fish<CR>
command Cdh execute 'cd' fnameescape(isdirectory(expand('%')) ? expand('%') : expand('%:h'))
nnoremap <Leader>v <Cmd>e $MYVIMRC<CR>
nnoremap <Leader>t <Cmd>e $dotfiles/nvim/lua/snippets.lua<CR>
" Local directories use Neovim's native browser.
" Keep these settings for netrw's remote browsing (e.g. scp:// via sshv).
let g:netrw_banner = 0
let g:netrw_list_hide = '^\.\.\?\/$'
nnoremap - <Plug>(nvim-dir-up)

nnoremap <Leader>h <Cmd>let v:hlsearch = !v:hlsearch \| echo 'v:hlsearch =' v:hlsearch<CR>
xnoremap <Leader>h <Cmd>let v:hlsearch = !v:hlsearch \| echo 'v:hlsearch =' v:hlsearch<CR>
nnoremap <Leader>r :%s###g<Left><Left>
nnoremap <M-r> cgn
nnoremap ]c /^\([<>\|]\)\1\{6}<CR>
nnoremap [c ?^\([<>\|]\)\1\{6}<CR>
" https://vim.fandom.com/wiki/Search_for_visually_selected_text
xnoremap <Leader>/ "zy/\V<C-R>=substitute(escape(@z,'/\'),'\n','\\n','g')<CR><CR>
xnoremap <silent> <Leader>n :s/^/\=line('.')-line("'<")+1.'. '/<CR>:nohlsearch<CR>
xmap <Leader>r <Leader>/<Leader>r
xnoremap <M-r> :s###g<Left><Left>

nnoremap q <Cmd>quit<CR>
nnoremap <M-q> q
noremap <C-q> <Cmd>qall!<CR>
inoremap <C-q> <Esc>:qall!<CR>
noremap <C-s> <Cmd>xit<CR>
inoremap <C-s> <Esc>:xit<CR>
noremap <M-a> <Cmd>cq<CR>
inoremap <M-a> <Esc>:cq<CR>

let g:orig_file = get(g:, 'orig_file', resolve(expand('%:p')))
nnoremap <M-CR> <Cmd>lua require('rendezvous').quit_and_run()<CR>
inoremap <M-CR> <Cmd>lua require('rendezvous').quit_and_run()<CR>
snoremap <M-CR> <Esc><Cmd>lua require('rendezvous').quit_and_run()<CR>
nnoremap <M-v> <Cmd>lua require('rendezvous').fzf_widget_request('path-widget')<CR>
inoremap <M-v> <Esc><Cmd>lua require('rendezvous').fzf_widget_request('path-widget')<CR>
nnoremap <M-o> <Cmd>lua require('rendezvous').fzf_widget_request('recents-widget')<CR>
inoremap <M-o> <Esc><Cmd>lua require('rendezvous').fzf_widget_request('recents-widget')<CR>

inoremap <C-a> <C-o>^
inoremap <C-d> <Del>
inoremap <C-k> <C-\><C-o>D
cnoremap <C-a> <Home>
cnoremap <C-d> <Del>

xnoremap > >gv
xnoremap < <gv
nmap <C-_> gcc
imap <C-_> <C-o>gcc
xmap <C-_> gc

nnoremap ]p ]p=`]
nnoremap ]P ]P=`]
nnoremap ]<M-p> "+]p=`]
nnoremap ]<M-P> "+]P=`]

nnoremap x "_x
nnoremap X "_X
nnoremap c "_c
xnoremap c "_c
nnoremap C "_C
xnoremap C "_C
nnoremap s "_s
xnoremap s "_s
nnoremap S "_S
xnoremap S "_S
nnoremap <BS><BS> "_dd
nnoremap <BS> "_d
xnoremap <BS> "_d
snoremap <BS> <BS>a
nnoremap gp `[v`]
nnoremap <Leader>p "+p
nnoremap <Leader>P "+P
nnoremap Y "+y
nnoremap YY "+yy
xnoremap Y "+y
nnoremap D "+d
nnoremap DD "+dd
xnoremap D "+d
nnoremap <M-y> "+y
nnoremap <M-y><M-y> "+yy
xnoremap <M-y> "+y
nnoremap <M-c> "+c
nnoremap <M-c><M-c> "+cc
xnoremap <M-c> "+c
nnoremap <M-d> "+d
nnoremap <M-d><M-d> "+dd
xnoremap <M-d> "+d
nnoremap <Leader>d <Cmd>execute '.,.+'.(v:count1-1).'t.'<CR>

set completeopt=menuone,noselect,popup
set complete+=U,kspell,i,d,Fv:lua.require'relcxcf'.complete,o
set complete^=Fv:lua.require'snippets'.complete
set pumheight=8

inoremap <C-n> <Cmd>set spell<CR><C-n>
inoremap <C-p> <Cmd>set spell<CR><C-p>
inoremap <C-x><C-f> <Cmd>lua require('relcxcf').start()<CR>
inoremap <C-Space> <Cmd>lua require('relcxcf').space()<CR>
if !exists('g:loaded_copilot')
	inoremap <expr> <Tab> pumvisible() ? '<C-n>' : '<Tab>'
endif
inoremap <expr> <S-Tab> pumvisible() ? '<C-p>' : '<S-Tab>'
inoremap <silent><expr> <C-e> pumvisible() ? "\<C-e>" :
		\ exists('*copilot#AcceptLine') ? copilot#AcceptLine("\<C-o>$") : "\<C-o>$"
function s:insert_abbreviation_key() abort
	" Ctrl-] starts or advances tag completion in these modes.
	return index(['ctrl_x', 'tags'], complete_info(['mode']).mode) < 0 ? "\<C-]>" : ''
endfunction
inoremap <silent><expr> <M-f> exists('*copilot#AcceptWord')
			\ ? copilot#AcceptWord(<SID>insert_abbreviation_key() . "\<Esc>f")
			\ : <SID>insert_abbreviation_key() . "\<Esc>f"
highlight PmenuMatch cterm=underline
highlight PmenuMatchSel cterm=none
highlight PmenuThumb ctermbg=8
highlight NormalFloat cterm=reverse
" Only time we use a non-base16 color. Keeps copilot suggestions visible in comments which are cterm=8.
highlight CopilotSuggestion ctermfg=244
let g:copilot_filetypes = {
			\ '*': v:true,
			\ }

command -bar -bang -nargs=0 Mkdirp write<bang> ++p
nnoremap <Leader>m <Cmd>Mkdirp<CR>

command DiffOrig lua require('diff').orig()

nnoremap <Leader>w <Cmd>%s/\s\+$//<CR>
nnoremap <Leader>- <Cmd>%s/^\s*[+-]//<CR>
xnoremap <Leader>- :s/^\s*[+-]//<CR>
nnoremap <Leader><Tab> <Cmd>b#<CR>
nnoremap <M-w> /^\s\+
command -bar Note lua require('note').latest()
command -bar -count=1 NotePrev lua require('note').prev(<count>)
command -bar -count=1 NoteNext lua require('note').next(<count>)
nnoremap <M-n> <Cmd>execute 'NoteNext' v:count1<CR>
nnoremap <M-p> <Cmd>execute 'NotePrev' v:count1<CR>
nnoremap Z zz

nnoremap <Leader>e <Cmd>terminal<CR><Cmd>startinsert<CR>
command -bar -range=% Reverse <line1>,<line2>global/^/m<line1>-1 | nohlsearch
xnoremap <M-v> :Reverse<CR>
xnoremap <Leader>v :Reverse<CR>

nnoremap <M-g> :silent grep ''<Left>
nnoremap <Leader>g :silent grep ''<Left>
command -nargs=+ Find lua require('find').run(<q-args>)
command -nargs=+ Findg lua require('find').run(<q-args>, 'g')
command -nargs=+ Findf lua require('find').run(<q-args>, 'F')
nnoremap <M-f> :Findg<Space>**<Left>
nnoremap <Leader>f :Find<Space>
nnoremap <Leader>q <Cmd>execute getqflist({'winid': 0}).winid ? 'cclose' : 'copen'<CR>
command -bar Lvim lua require('quickfix').lvim()
nnoremap <Leader>l <Cmd>lua require('quickfix').toggle_location_list()<CR>
nnoremap <Leader>[ <Cmd>execute (getloclist(0, {'winid': 0}).winid ? 'lprevious' : 'colder') v:count1<CR>
nnoremap <Leader>] <Cmd>execute (getloclist(0, {'winid': 0}).winid ? 'lnext' : 'cnewer') v:count1<CR>
let &quickfixtextfunc = "v:lua.require'quickfix'.fmt"
highlight link qfLineNr Type
highlight QuickFixLine ctermfg=0 ctermbg=11

set grepprg=vgrep
let &grepformat = "%f\t%l\t%c\t%m"
" Cancel the highlighted completion before navigating so CompleteDone won't expand it.
function s:cancel_completion_key() abort
	return pumvisible() ? "\<C-e>" : ''
endfunction
inoremap <expr> <M-h> v:lua.vim.snippet.active()
		\ ? <SID>cancel_completion_key() . "\<Cmd>lua require('snippets').stop()\<CR>"
		\ : <SID>insert_abbreviation_key() . "\<Esc>h"
snoremap <expr> <M-h> v:lua.vim.snippet.active()
		\ ? "\<Cmd>lua require('snippets').stop()\<CR>\<Esc>i" : "\<Esc>h"
inoremap <expr> <M-j> <SID>cancel_completion_key() . "\<Cmd>lua require('snippets').jump(-1)\<CR>"
snoremap <M-j> <Cmd>lua require('snippets').jump(-1)<CR>
inoremap <expr> <M-k> <SID>cancel_completion_key() . "\<Cmd>lua require('snippets').jump(1)\<CR>"
snoremap <M-k> <Cmd>lua require('snippets').jump(1)<CR>
inoremap <expr> <M-l> pumvisible() && v:lua.require'snippets'.completion_selected()
		\ ? "\<C-y>" : "\<Cmd>lua require('snippets').expand()\<CR>"
snoremap <M-l> <Esc>`>a<Cmd>lua require('snippets').expand()<CR>
inoremap <expr> <CR> <SID>insert_abbreviation_key()
		\ . "\<Cmd>lua while vim.snippet.active() do vim.snippet.stop() end\<CR>\<CR>"
snoremap <C-u> <C-g>"_c<C-u>
snoremap <C-k> <C-g>"_c<C-\><C-o>D
vnoremap <C-a> <Esc>`<i
vnoremap <c-e> <Esc>`>a
xnoremap I <Esc>`<i
xnoremap A <Esc>`>a
snoremap <C-d> <Esc><C-d>

function s:is_config_file(path) abort
	let path = resolve(a:path)
	return (stridx(path, s:config_dir . '/') == 0 && fnamemodify(path, ':e') ==# 'vim')
			\ || (stridx(path, s:config_dir . '/lua/') == 0 && fnamemodify(path, ':e') ==# 'lua')
endfunction

function s:queue_config_reload() abort
	autocmd! aqsnow SafeState
	autocmd aqsnow SafeState * ++once execute 'source' fnameescape($MYVIMRC)
endfunction

" For BufReadPost's restore_cursor.
filetype on
augroup aqsnow
	autocmd!
	autocmd ModeChanged,RecordingEnter * call <SID>set_mode_highlight(v:true)
	autocmd RecordingLeave * call <SID>set_mode_highlight(v:false)
	autocmd QuickFixCmdPost grep ++nested call setqflist([], 'a', {'context': {'cwd': getcwd()}}) | copen
	autocmd FileType qf let &l:statusline = " %<%{v:lua.require'quickfix'.title()} %=" . s:vcs_statusline . ' '
	autocmd FocusLost,BufLeave * nested if !empty(getbufinfo({'bufmodified': 1})) | doautoall <nomodeline> aqsnow User Autosave | endif
	" New files wait for an explicit save.
	autocmd User Autosave nested if &modified && !&readonly && filereadable(expand('%:p')) | silent update | endif
	autocmd BufWritePre,FileWritePre * if expand('<afile>') !~# '://' | call mkdir(expand('<afile>:p:h'), 'p') | endif
	autocmd filetype gitcommit lua require('gitcommit').setup()
	autocmd filetype html,json,jsonc,json5,css setlocal et ts=2
	autocmd FileType markdown lua require('markdown').setup()
	autocmd filetype fish setlocal et formatprg=fish_indent
	autocmd filetype gitconfig let &l:commentstring='# %s'
	autocmd FileType help setlocal concealcursor=nc number
	autocmd BufNewFile *:[0-9]* nested lua require('file:n:c').open()
	autocmd BufNewFile * if expand('<abuf>') == bufnr() && &buftype == '' | setlocal modified | endif
	autocmd BufRead,BufNewFile gitconfig,*.gitconfig setfiletype gitconfig
	autocmd BufRead,BufNewFile *.json setlocal syntax=json5
	autocmd BufReadPost * call <SID>restore_cursor()
	autocmd filetype sh let &l:formatprg='shfmt -s'
	autocmd BufWritePost * if <SID>is_config_file(expand('<afile>:p')) | call <SID>queue_config_reload() | endif
	autocmd filetype diff lua require('diff').setup()
	autocmd filetype netrw nnoremap <buffer> <nowait> q <Cmd>quit<CR>
augroup END
if v:vim_did_enter
	silent doautoall <nomodeline> aqsnow FileType
	lua require('gitstatus').setup()
else
	autocmd aqsnow VimEnter * ++once lua require('gitstatus').setup()
endif

function s:restore_cursor() abort
	" Commit messages, rebase todos, and diffs start at the top.
	if &filetype =~# 'commit' || &filetype ==# 'gitrebase' || &diff
		return
	endif
	if line("'\"") > 0
		if line("'\"") <= line('$')
			normal! g`"
		else
			keepjumps normal! G
		endif
	endif
endfunction
