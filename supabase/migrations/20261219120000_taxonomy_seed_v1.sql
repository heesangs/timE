-- 자동 생성 파일. 직접 고치지 않는다.
-- 원본: ingestion/taxonomy/v1.json (2026-12-19 승인), 생성: node scripts/gen-taxonomy-sql.mjs
-- B1: 분류 어휘 v1 시드 70개. 부모를 먼저 넣는다 (docs/TAXONOMY.md 4절).
-- 되돌리기: 어휘를 쓰는 연결(event_terms, person_terms)이 없을 때 taxonomy_version = 1 행을 자식부터 지운다.

insert into public.taxonomy_terms (taxonomy_version, facet, slug, label, definition)
select 1, v.facet, v.slug, v.label, v.definition
from (values
  ('value', 'freedom', '자유', '스스로 고르고 얽매이지 않는 것을 중히 여김'),
  ('value', 'security', '안정', '예측할 수 있고 흔들리지 않는 삶을 중히 여김'),
  ('value', 'family', '가족', '가족과의 유대와 책임을 중히 여김'),
  ('value', 'relationships', '관계', '사람들과 함께하고 연결되는 것을 중히 여김'),
  ('value', 'achievement', '성취', '목표를 이루고 결과를 내는 것을 중히 여김'),
  ('value', 'growth', '성장', '어제보다 나아지는 것을 중히 여김'),
  ('value', 'contribution', '기여', '다른 사람이나 공동체에 보탬이 되는 것을 중히 여김'),
  ('value', 'fairness', '공정', '옳고 공평한 것을 중히 여김'),
  ('value', 'creativity', '창의', '새로운 것을 만들고 표현하는 것을 중히 여김'),
  ('value', 'integrity', '원칙', '말과 행동을 일치시키고 원칙을 지키는 것을 중히 여김'),
  ('value', 'balance', '여유·균형', '일과 쉼, 나와 타인 사이의 균형을 중히 여김'),
  ('concern', 'career-direction', '진로', '무엇을 하며 살지 정하지 못함'),
  ('concern', 'livelihood', '생계', '먹고사는 문제, 경제적 어려움'),
  ('concern', 'relationship-conflict', '관계 갈등', '가까운 사람과의 다툼이나 멀어짐'),
  ('concern', 'family-duty', '가족에 대한 책임', '부양, 돌봄, 가족의 기대'),
  ('concern', 'self-doubt', '자기 의심', '내가 해낼 수 있을지, 맞는 길인지 의심함'),
  ('concern', 'uncertain-future', '불확실한 앞날', '앞으로 어떻게 될지 알 수 없어 불안함'),
  ('concern', 'timing', '늦었다는 느낌', '나이나 시기 때문에 늦었다고 느낌'),
  ('concern', 'fear-of-failure', '실패에 대한 두려움', '실패할까 봐 시작하거나 계속하기를 망설임'),
  ('concern', 'work-life-balance', '일과 삶의 균형', '일이 삶의 다른 부분을 밀어냄'),
  ('concern', 'loneliness', '외로움', '곁에 사람이 없거나 이해받지 못한다고 느낌'),
  ('concern', 'lack-of-recognition', '인정받지 못함', '노력이나 결과가 알려지지 않거나 평가받지 못함'),
  ('concern', 'identity', '나다움', '내가 누구인지, 무엇을 원하는지 모름'),
  ('concern', 'leaving-or-staying', '떠날지 머물지', '사는 곳이나 속한 곳을 떠날지 망설임'),
  ('trait', 'persistent', '끈기', '어려워도 오래 붙잡고 계속함'),
  ('trait', 'curious', '호기심', '모르는 것을 알고 싶어 하고 찾아 나섬'),
  ('trait', 'bold', '대담함', '위험이 있어도 과감하게 나섬'),
  ('trait', 'cautious', '신중함', '충분히 따져 본 뒤 움직임'),
  ('trait', 'independent-minded', '독립심', '남의 기준보다 자기 판단을 따름'),
  ('trait', 'collaborative', '협력', '다른 사람과 함께 일을 이룸'),
  ('trait', 'reflective', '성찰', '자기 경험을 돌아보고 기록함'),
  ('trait', 'adaptable', '적응력', '바뀐 환경에 맞춰 방식을 바꿈'),
  ('trait', 'ambitious', '큰 포부', '크고 높은 목표를 세움'),
  ('trait', 'empathetic', '공감', '다른 사람의 처지를 헤아림'),
  ('trait', 'disciplined', '성실', '정한 일을 꾸준히 규칙적으로 함'),
  ('trait', 'playful', '유쾌함', '일과 삶에 놀이와 유머를 들임'),
  ('theme', 'education', '배움의 시기', '학교, 수련, 독학 등 배우는 데 집중한 경험'),
  ('theme', 'first-work', '첫 일', '처음으로 일을 시작한 경험'),
  ('theme', 'career-shift', '진로 전환', '하던 일에서 다른 일로 옮긴 경험'),
  ('theme', 'founding', '창업·시작', '단체, 회사, 활동을 새로 세운 경험'),
  ('theme', 'creative-work', '창작', '작품이나 결과물을 만든 경험'),
  ('theme', 'migration', '떠남·이주', '살던 곳을 떠나 다른 곳에 자리 잡은 경험'),
  ('theme', 'family-life', '가족을 이룸', '결혼, 동거, 자녀 등 가족을 꾸린 경험'),
  ('theme', 'grief', '상실과 애도', '가까운 사람이나 소중한 것을 잃고 견딘 경험'),
  ('theme', 'challenge', '도전', '결과가 불확실한 일에 뛰어든 경험'),
  ('theme', 'hardship', '역경', '가난, 전쟁, 재난 등 바깥의 어려움을 견딘 경험'),
  ('theme', 'wandering', '방황·모색', '방향을 찾지 못하고 이것저것 해 본 시기'),
  ('theme', 'new-beginning', '새로운 시작', '설레는 마음으로 새 국면에 들어선 경험'),
  ('theme', 'rest', '쉼·평온', '속도를 늦추고 머문 시기'),
  ('theme', 'recognition', '인정·성공', '노력이 알려지고 평가받은 경험'),
  ('interest', 'arts', '예술', '예술 전반'),
  ('interest', 'science', '과학', '자연과학, 수학, 연구'),
  ('interest', 'sports', '운동', '스포츠, 신체 활동'),
  ('interest', 'business', '사업·경제', '장사, 경영, 금융'),
  ('interest', 'teaching', '가르침', '교육, 지도, 멘토링'),
  ('interest', 'nature', '자연', '자연, 환경, 동식물'),
  ('interest', 'travel', '여행·탐험', '여행, 탐험, 다른 문화'),
  ('interest', 'society', '사회', '공동체, 사회 문제, 공공 활동. 정치 성향은 기록하지 않는다'),
  ('interest', 'history', '역사', '역사, 기록, 유산'),
  ('interest', 'making', '만들기', '공예, 요리, 손으로 만드는 일')
) as v (facet, slug, label, definition);

insert into public.taxonomy_terms (taxonomy_version, facet, slug, label, definition, parent_id)
select 1, v.facet, v.slug, v.label, v.definition,
       (select p.id from public.taxonomy_terms p
        where p.taxonomy_version = 1 and p.facet = v.facet and p.slug = v.parent)
from (values
  ('value', 'independence', '자립', '남에게 기대지 않고 제 힘으로 서는 것', 'freedom'),
  ('value', 'recognition', '인정', '다른 사람에게 인정받고 평가받는 것을 중히 여김', 'achievement'),
  ('value', 'learning', '배움', '새로 알고 익히는 것 자체를 중히 여김', 'growth'),
  ('value', 'wellbeing', '돌보는 삶', '몸과 마음을 돌보는 생활 방식을 중히 여김. 건강 상태 정보가 아니다', 'balance'),
  ('concern', 'career-change', '일을 바꿀지', '지금 하는 일을 계속할지 바꿀지 망설임', 'career-direction'),
  ('theme', 'parenting', '양육', '아이를 키운 경험', 'family-life'),
  ('interest', 'visual-art', '미술', '그림, 조각, 디자인', 'arts'),
  ('interest', 'music', '음악', '연주, 작곡, 노래', 'arts'),
  ('interest', 'literature', '문학·글쓰기', '시, 소설, 기록, 저널리즘', 'arts'),
  ('interest', 'technology', '기술', '발명, 공학, 소프트웨어', 'science')
) as v (facet, slug, label, definition, parent);
