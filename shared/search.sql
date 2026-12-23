-- Bind query and current calendar year. Keep a whole title ahead of parsing.
WITH input(q,y) AS (VALUES(trim(?),CAST(? AS INTEGER))),
tokens AS (
 SELECT q,y,replace(replace(replace(replace(replace(replace(replace(replace(replace(
 replace(replace(replace(q,'去年',''),'今年',''),'京东',''),'当当',''),'还没读',''),'未读',''),'购买',''),'买',''),'的',''),'书',''),'在',''),'我','') AS rest,
 EXISTS(SELECT 1 FROM books WHERE title=q OR author=q OR isbn=q) AS exact
 FROM input
), plan AS (
 SELECT *, CASE WHEN q='' OR exact OR q GLOB '[0-9]*' AND q NOT GLOB '*[^0-9]*' THEN 'local'
 WHEN rest='' AND (instr(q,'去年')+instr(q,'今年')+instr(q,'京东')+instr(q,'当当')+instr(q,'未读')+instr(q,'没读'))>0
 AND NOT (instr(q,'去年') AND instr(q,'今年')) AND NOT (instr(q,'京东') AND instr(q,'当当')) THEN 'filter'
 WHEN instr(q,'推荐') OR instr(q,'关于') OR instr(q,'适合') OR instr(q,'帮我') OR instr(q,'哪些') OR length(q)>7 THEN 'enhance'
 ELSE 'local' END AS route FROM tokens LIMIT -1 OFFSET 0
)
SELECT route,id,title,author FROM plan LEFT JOIN books ON
 CASE WHEN exact AND q<>'' THEN title=q OR author=q OR isbn=q
 WHEN route='filter' THEN
 (NOT instr(q,'去年') OR acquired=y-1) AND (NOT instr(q,'今年') OR acquired=y)
 AND (NOT instr(q,'京东') OR platform='京东') AND (NOT instr(q,'当当') OR platform='当当')
 AND (NOT (instr(q,'未读') OR instr(q,'没读')) OR unread=1)
 ELSE q='' OR instr(title,q) OR instr(author,q) OR instr(isbn,q) OR instr(aliases,lower(q))
 END
ORDER BY entered_at DESC, id ASC LIMIT 80
