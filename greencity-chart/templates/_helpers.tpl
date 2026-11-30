{{- define "greencity.name" -}}
{{- default "greencity" .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "greencity.fullname" -}}
{{- if .Values.fullnameOverride -}}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- include "greencity.name" . -}}
{{- end -}}
{{- end -}}

{{- define "greencity.selectorLabels" -}}
app.kubernetes.io/name: {{ include "greencity.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{- define "greencity.labels" -}}
{{ include "greencity.selectorLabels" . }}
app.kubernetes.io/version: {{ .Values.image.tag | default .Chart.AppVersion | trunc 63 | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" }}
{{- end -}}

{{- define "greencity.serviceAccountName" -}}
{{- default (include "greencity.fullname" .) .Values.serviceAccount.name -}}
{{- end -}}

{{- define "greencity.secretName" -}}
{{- default (printf "%s-env" (include "greencity.fullname" .)) .Values.externalSecret.targetName -}}
{{- end -}}

{{/* Image reference: digest wins over tag, "latest" is rejected. */}}
{{- define "greencity.image" -}}
{{- $repo := required "image.repository is required" .Values.image.repository -}}
{{- if .Values.image.digest -}}
{{- printf "%s@%s" $repo .Values.image.digest -}}
{{- else -}}
{{- $tag := required "set image.digest or image.tag" .Values.image.tag -}}
{{- if eq $tag "latest" -}}
{{- fail "image.tag 'latest' is not allowed; use a git SHA tag or a digest" -}}
{{- end -}}
{{- printf "%s:%s" $repo $tag -}}
{{- end -}}
{{- end -}}
