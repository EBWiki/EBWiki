@UC-01
Feature: UC-01 An editor adds a case photo that fits
  Every case photo is shown as the same 250x250 square, cut from the middle
  of the upload. A JPG, PNG or GIF at least 250x250 pixels is saved.

  Background:
    Given I am signed in as an editor
    And a case exists

  Scenario Outline: A photo at least 250x250 is saved (<shape>)
    When I upload "<photo>" on the case's edit page
    Then I see "Case was updated!"
    And the case's photo is "<photo>"

    Examples:
      | photo                 | shape                       |
      | portrait_400x500.png  | taller than the square      |
      | square_250x250.png    | exactly the square          |
      | landscape_600x300.jpg | wide, cut down to a square  |

  Scenario: The case page shows the case picture made from the upload
    When I upload "portrait_400x500.png" on the case's edit page
    Then the case page shows the case picture made from "portrait_400x500.png"
