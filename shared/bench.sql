WITH RECURSIVE n(x) AS (SELECT 4 UNION ALL SELECT x+1 FROM n WHERE x<10000)
INSERT INTO books(id,title,author,isbn,platform,acquired,unread)
SELECT x,'测试图书'||x,'作者'||(x%3000),'TEST-'||x,'京东',2020+x%7,x%2 FROM n;
