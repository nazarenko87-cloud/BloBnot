import os, json, random, shutil, sys, time
random.seed(3); root='vault'
if os.path.exists(root): shutil.rmtree(root)
os.makedirs(root)
W='сад окно дорога список задача поезд книга рецепт молоко план встреча ремонт краска письмо вечер город лампа река'.split()
def put(p,t):
    p=os.path.join(root,p); os.makedirs(os.path.dirname(p),exist_ok=True); open(p,'w',encoding='utf-8',newline='').write(t)
    when=time.time()-random.randint(0,90*86400); os.utime(p,(when,when))
folders=['Работа','Дом','Поездки','Рецепты']
for i in range(300):
    f=random.choice(folders+['']); t=f'Заметка {i}'
    put(f'{f}/{t}.md' if f else f'{t}.md', f'# {t}\n\n'+'\n\n'.join(' '.join(random.choices(W,k=20)).capitalize()+'.' for _ in range(random.randint(1,6)))+'\n')
put('Дом/Проба.md','---\nstatus: open\n---\n# Проба\n\nТекст с **жирным**, *косым* и `кодом`.\n\n- [ ] купить краску\n- [x] вынести мусор\n  - [ ] вложенный пункт\n- просто пункт\n\n## Раздел\n\nСсылка на [[Заметка 5]] и [[Заметка 7|седьмую]], а также [[Новая из ссылки]]. Сайт https://example.com и [сайт](https://example.org).\n\nНапомнить {{remind:2027-01-05T10:00}} про сад.\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\n```\nкод\n```\n\n> цитата\n\n![фото](attachments/x.png)\n')
put('CRLF.md','# CRLF\r\n\r\nпервая\r\nвторая\r\n')
put('Смешанная.md','# Смешанная\r\n\r\nодна\nдве\r\nтри\n')
put('Опасная.md','# Опасная\n\n<img src=x onerror="window.hacked=1"><script>window.hacked=1</script>\n\n[клик](javascript:window.hacked=1)\n\n[[<img src=x onerror=window.hacked=1>]]\n')
put('Тайная.md','# Тайная\n\nсекретноеслово внутри\n')
put('Длинная.md','# Длинная\n\n'+'\n\n'.join(' '.join(random.choices(W,k=40)) for _ in range(2000)))
put('secret.json',json.dumps(['Тайная'],ensure_ascii=False)); put('pinned.json',json.dumps(['CRLF']))
put('project_colors.json',json.dumps({'Дом':5,'Работа':8},ensure_ascii=False))
put('settings.json',json.dumps({'themeMode':'light','themeStyle':'classicblue','openForReading':True,'lineNumbers':True,'editorScale':1.1,'language':'ru'}))
