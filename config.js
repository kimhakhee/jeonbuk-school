// 전북스쿨 환경 설정 (Supabase 서울 리전 연결 완료)
// 공개용 키(sb_publishable_...)만 사용하며, 모든 데이터와 첨부파일은 DB·Storage 행 수준 보안(RLS)으로 보호됩니다.
// 주의: 관리자용 비밀 키(secret / service_role)는 절대 이 파일이나 GitHub 저장소에 넣지 마세요.
window.JBSCHOOL_CONFIG = {
  supabaseUrl: 'https://snaiixfkwvjhjmesbwvi.supabase.co',
  supabaseAnonKey: 'sb_publishable_rUYAYAydpD6qLK_Oh-BY6g_B-ll92vA',
  allowedDomains: ['jbedu.kr', 'jbe.go.kr'],
  operatorEmail: 'kimhh0904@gmail.com'
};
