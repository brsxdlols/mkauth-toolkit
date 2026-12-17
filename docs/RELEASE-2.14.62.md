# v2.14.62 - Mensagens e mapa mobile mais leve

O addon deixa de limitar a seleção a 500 clientes na preparação de E-mail, WhatsApp e SMS. A seleção completa segue para o compositor nativo, com revisão antes do envio, conferência de permissões e agrupamento de destinos repetidos. A consulta de destinatários é dividida internamente em lotes, sem cortar a lista selecionada.

No celular, os avisos são menores, ficam entre as colunas dos controles, exibem somente o mais recente e possuem botão de fechar. Avisos idênticos são suprimidos por 30 segundos, evitando pilhas de notificações repetidas.

A atualização visual é adiada durante o arrasto e zoom no celular. Os marcadores são reutilizados quando a mesma seleção e os mesmos dados continuam visíveis. Só a camada ativa recebe marcadores; conteúdos de popup são gerados quando abertos. Sombras dos ícones são suspensas durante o movimento.

Validação: composição com 1.200 destinatários fictícios em tabelas temporárias, bloqueio de clientes fora do escopo, permissão, CSRF e canal; ponte nativa sem envio automático; 1.200 marcadores Leaflet, render repetido sem reconstrução, camada inativa vazia e atualização após o arrasto; avisos deduplicados, compactos e fecháveis; seleção por toque e filtros de contrato. Nenhuma mensagem real foi enviada nos testes.
