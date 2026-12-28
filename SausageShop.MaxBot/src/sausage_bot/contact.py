from .views import MENU, Buttons, Data, View


def contact_view(form: Data) -> View:
    step = form["step"]
    if step == "none":
        return "Откройте /orders и выберите заказ, чтобы указать доставку.", MENU, None
    if step == "saved":
        return "Данные доставки сохранены.", MENU, None

    def button(label: str, action: str) -> tuple[str, str]:
        return label, f"contact:{action}:{form['token']}"

    name = f"{form.get('first')} {form.get('last')}"
    phone, address = form.get("phone"), form.get("address")
    questions = {
        "nameCheck": (f"Получатель тот же?\n{name}", "name"),
        "phoneCheck": (f"Оставить этот номер телефона?\n{phone}", "phone"),
        "addressCheck": (f"Доставить по тому же адресу?\n{address}", "address"),
    }
    rows: Buttons = []
    if step in questions:
        prompt, change = questions[step]
        rows.append([button("Да", "yes"), button("Изменить", change)])
    elif step == "review":
        prompt = f"Проверьте данные доставки\n{name}\n{phone}\n{address}\n\nСохраним их для следующих заказов."
        prompt += (
            " После подтверждения заказ поступит на рассмотрение."
            if form["confirming"]
            else " После сохранения заказ снова поступит на рассмотрение."
        )
        rows.append(
            [button("Подтвердить заказ" if form["confirming"] else "Сохранить доставку", "save")]
        )
        rows.append(
            [button("Получатель", "name"), button("Телефон", "phone"), button("Адрес", "address")]
        )
    else:
        prompt = {
            "first": "Введите имя получателя. После подтверждения сохраним данные для следующих заказов.",
            "last": "Введите фамилию получателя.",
            "phone": "Введите телефон для связи, например +7 900 000-00-00.",
            "address": "Укажите город, улицу, дом и квартиру в одном сообщении.",
        }[step]
        if form.get("error"):
            prompt = "Проверьте ввод. " + prompt
    rows.append([button("Прервать ввод", "abort")])
    return f"Доставка · заказ №{form['orderId']}\n\n{prompt}", rows, None
