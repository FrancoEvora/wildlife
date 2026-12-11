# Arisa Imagem 1.5.1

Aplicativo nativo para iPhone com iOS 17 ou posterior. O instalador baixa pesos diretamente do distribuidor. A geração recebe os parâmetros e devolve um PNG no próprio aparelho. O app solicita acesso de adição a Fotos quando você toca em **Salvar em Fotos**.

## Usar no iPhone

1. No Sideloadly, selecione o iPhone e assine o IPA com sua conta habitual.
2. Na tela **Pessoas** ou em **Livre → Fotografia**, toque em **Baixar modelo fotográfico**. O pacote Realistic Vision 5.1 tem 916.522.756 bytes e pode ser instalado diretamente. O app reconhece uma instalação anterior. Também é possível transferir o ZIP oficial para o iPhone e escolher **Importar o ZIP oficial de Arquivos**.
3. Selecione quem aparece, o ambiente, a ação, a roupa, o estilo visual e o enquadramento. Para uma situação própria, use **Outro ambiente…**. As opções em português são convertidas em instruções para o modelo. Nos modos Pessoas e Livre, o app interpreta localmente descrições curtas de pessoa, roupa, cor e enquadramento. Para outras descrições identificadas como português, solicita a tradução do sistema no iOS 18 ou posterior. O iOS pode pedir a instalação do par português–inglês no primeiro uso.
4. Toque em **Gerar imagem**. Depois de instalar os pesos, a geração funciona em modo avião. O modo **Livre** aceita uma descrição única. **Paisagens** inclui o modelo Horizonte e já pode ser usado desde a instalação do IPA.

Em pedidos de corpo inteiro, o app orienta a composição e estima a posição da cabeça e dos tornozelos. Se a primeira imagem falhar nessa verificação, tenta a semente seguinte. A imagem escolhida exibe a semente usada e, quando necessário, um aviso de enquadramento. A pontuação de enquadramento usa a cabeça e os tornozelos.

Nos modos Pessoas e Livre, a geração e o refinamento facial usam o classificador opcional de conteúdo desativado. Os pacotes já instalados nas versões 1.3 e 1.4 continuam compatíveis. Os diretórios de pesos ficam fora do backup do iCloud. Mantenha o app em primeiro plano durante a instalação e a geração. Um download interrompido pode continuar dos bytes já gravados.

Em **Livre**, **Fotografia** é o padrão e usa o Realistic Vision 5.1. **Seguir o texto** permite escolher o estilo na descrição e aproveita o modelo genérico quando instalado. Em cenas simples com uma pessoa, o app tenta outra composição se o detector identificar mais de um rosto ou mais de duas mãos. A detecção não avalia cada dedo. [Pesos de SG161222](https://huggingface.co/SG161222/Realistic_Vision_V5.1_noVAE). [Distribuição Core ML por TokForge e licença](https://huggingface.co/darkmaniac7/TokForge-RealisticVision-5.1-CoreML-6bit).

O ajuste **Refinar rostos pequenos** detecta rostos em recortes sobrepostos e usa o codificador de imagem do pacote instalado para reconstruir detalhes em um recorte de 512 × 512. O refino exige margem ao redor do rosto e atende rostos de até um quinto da largura da cena. O aplicativo alinha os traços detectados, suaviza a borda da região editada e exporta a cena com 2048 × 2048 quando pelo menos uma correção é aplicada. O restante da cena é ampliado. Em **Ajustes de geração**, você pode desligar esse tratamento.

## Modelos

| Modo | Origem | Entrada | Saída |
| --- | --- | --- | --- |
| Pessoas | Realistic Vision 5.1 para as direções fotográficas e modelo disponível para ilustração | Elenco, ambiente, aparência, ação, enquadramento, estilo e semente | Imagem de 512 × 512 |
| Horizonte | Modelo generativo linear treinado para este app | Cenário, luz e semente | Ilustração PNG de 1024 × 1024 |
| Livre | Realistic Vision 5.1 em Fotografia. Em Seguir o texto, Stable Diffusion 1.5 quando instalado ou Realistic Vision 5.1 | Descrição, semente e número de passos | Imagem de 512 × 512 |

Horizonte aprende a distribuição de contornos, posição e raio do disco solar para três cenários. O treino ajusta a média e 16 componentes principais por cenário usando 2.048 composições sintéticas por classe. O arquivo `Horizonte.mlmodel` contém 8.313 coeficientes. Recebe um vetor latente de 51 valores e devolve 163 parâmetros de composição. O renderizador Swift aplica a paleta de luz, desenha os contornos e finaliza a imagem. O gerador fotográfico usa os pesos pré-treinados do Realistic Vision 5.1. Nenhum ajuste com fotografias pessoais foi realizado. Horizonte também roda separadamente em Core ML com esse contrato de entrada e saída.

No conjunto sintético de validação (128 amostras por classe), a raiz do erro quadrático médio para os parâmetros normalizados foi de 0,0223 para serras, 0,0082 para represas e 0,0118 para dunas. Essa métrica avalia a representação das composições dentro desse domínio.

O pacote genérico de Stable Diffusion 1.5 é verificado com SHA-256 antes da extração. A revisão usada é `04a6a0bdd66fb8da470c14e56d762343ef579d88`. [Distribuição e ficha do modelo](https://huggingface.co/apple/coreml-stable-diffusion-v1-5-palettized). [ZIP oficial utilizado pelo app](https://huggingface.co/apple/coreml-stable-diffusion-v1-5-palettized/resolve/04a6a0bdd66fb8da470c14e56d762343ef579d88/coreml-stable-diffusion-v1-5-palettized_split_einsum_v2_compiled.zip).

## Reproduzir

No macOS com Xcode e XcodeGen, execute a partir da raiz do repositório:

```sh
bash arisa-imagem/Validation/build-ipa.sh
```

O script compila para iPhone físico, verifica a plataforma, a arquitetura e a presença do modelo compilado, e empacota um IPA para assinatura no Sideloadly. O fluxo de CI também compila para simulador e exercita o download, a integridade, a geração e a repetibilidade da semente.

Para treinar Horizonte novamente, use Python com NumPy, o compilador `protoc` e as definições do Core ML. O firmware do iPhone e a conta de assinatura não são necessários nesta etapa.

```sh
git clone https://github.com/apple/coremltools.git /tmp/arisa-coremltools
git -C /tmp/arisa-coremltools checkout a207b1a3452eafe02f2d870f486287834af2c82d
python3 arisa-imagem/Training/train.py --schema /tmp/arisa-coremltools/mlmodel/format --out Horizonte.mlmodel
```
