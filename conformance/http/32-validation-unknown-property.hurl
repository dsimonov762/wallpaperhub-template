# E7 (docs/SERVICE-SPEC.md section 5) for services whose create operation takes JSON: a property that the schema does not
# have is named in errors[] with the code UnknownProperty, and its value never comes back. The entry is errors[0] (the spec says
# so: the body is refused when it is read, before its values are validated). The asserts are on errors[0] on purpose: hurl
# versions disagree on what a jsonpath with several matches returns when there is only one (7.1.0 a list, 8.0.0 and 8.1.0 the
# value itself), so `includes` or a filter on the list works on one version and fails on the other; a path to one element does not.
# Variables: api_url, validation_path, validation_token, de_validation_title, de_unknown_property_message
# (the German text of validation.UnknownProperty with the property name already filled in)
POST {{api_url}}{{validation_path}}
Authorization: Bearer {{validation_token}}
Accept-Language: de
Content-Type: application/json
{"conformance-unknown-field":"conformance-secret-value-7"}
HTTP 400
[Asserts]
header "Content-Type" startsWith "application/problem+json"
header "Content-Language" == "de"
jsonpath "$.type" == "https://wallpaperhub.dev/problems/validation-failed"
jsonpath "$.title" == "{{de_validation_title}}"
jsonpath "$.errors[0].field" == "conformance-unknown-field"
jsonpath "$.errors[0].code" == "UnknownProperty"
jsonpath "$.errors[0].message" == "{{de_unknown_property_message}}"
body not contains "conformance-secret-value-7"
