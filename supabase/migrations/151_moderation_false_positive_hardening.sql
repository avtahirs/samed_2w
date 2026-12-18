begin;

delete from public.moderation_rules
where category='insult' and term='alçak';

insert into public.moderation_rules(category,action,severity,match_mode,term,language,label) values
('profanity','revise',70,'compact','siktir','tr','Filtre aşma amaçlı ağır küfür'),
('profanity','revise',72,'compact','orospu','tr','Filtre aşma amaçlı ağır küfür'),
('insult','revise',60,'compact','salak','tr','Filtre aşma amaçlı hakaret'),
('insult','revise',60,'compact','aptal','tr','Filtre aşma amaçlı hakaret'),
('insult','revise',65,'compact','gerizekalı','tr','Filtre aşma amaçlı hakaret'),
('insult','revise',70,'compact','şerefsiz','tr','Filtre aşma amaçlı hakaret'),
('threat','block',99,'compact','seni öldür','tr','Filtre aşma amaçlı doğrudan tehdit'),
('threat','block',98,'compact','seni gebert','tr','Filtre aşma amaçlı doğrudan tehdit'),
('threat','block',97,'compact','seni vur','tr','Filtre aşma amaçlı şiddet tehdidi'),
('profanity','revise',68,'word','fuck','en','Ağır küfür'),
('profanity','revise',72,'compact','fuckyou','en','Filtre aşma amaçlı ağır küfür'),
('threat','block',99,'compact','kill you','en','Filtre aşma amaçlı doğrudan tehdit')
on conflict(category,match_mode,term) do update set
  action=excluded.action,severity=excluded.severity,language=excluded.language,label=excluded.label,is_active=true;

commit;
